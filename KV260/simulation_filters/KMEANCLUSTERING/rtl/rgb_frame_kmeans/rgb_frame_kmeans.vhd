library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;
use work.portrait_grade.all;
use work.feedback_profiles.all;

entity rgb_frame_kmeans is
    generic (
        W          : positive;
        H          : positive;
        COLORS     : positive range 1 to 30 := 9;
        ITERATIONS : positive := 5;
        CARTOON    : boolean := true
    );
    port (
        clk, rst_n   : in  std_logic;
        src          : in  channel;
        input_ready  : out std_logic;
        dst          : out channel;
        output_ready : in  std_logic;
        rd_index     : in  natural;
        readback     : out std_logic_vector(31 downto 0);
        seed_select  : in  natural;
        wr_index     : in  natural;
        seed_data    : in  std_logic_vector(23 downto 0);
        frame_config_strobe : in std_logic := '0'
    );
end entity;

architecture rtl of rgb_frame_kmeans is
    constant N            : positive := W * H;
    constant STRIDE       : positive := (N - 1) / 1024 + 1;
    constant SAMPLE_COUNT : positive := (N - 1) / STRIDE + 1;
    constant MAX_DISTANCE : positive := 3 * 255 * 255;
    type states is (capture, flush_capture, grade_read, grade_write, initialize, weigh_sample, pick_sample, clear_sums,
                    read_pixel, classify, start_mean, divide_mean, next_center,
                    publish, send);
    type palette is array(natural range <>) of rgb8;
    subtype frame_palette is palette(0 to COLORS - 1);
    type weights is array(0 to SAMPLE_COUNT - 1) of natural range 0 to MAX_DISTANCE;
    -- 40 bits cover 255.5 * N including 4K/UHD frames.
    subtype accumulator is unsigned(39 downto 0);
    type sums3 is array(0 to 2) of accumulator;
    type sum_bank is array(0 to COLORS - 1) of sums3;
    type count_bank is array(0 to COLORS - 1) of natural range 0 to N;
    type byte_triplet is array(0 to 2) of unsigned(7 downto 0);
    type row_t is array(0 to W - 1) of q4;
    constant EXTRA_BITS : natural := 8 * boolean'pos(CARTOON);
    signal olive_pixels : natural range 0 to N;
    signal use_portrait_profile : boolean;
    type memory is array(0 to N - 1) of std_logic_vector(23+EXTRA_BITS downto 0);

    signal state : states;
    signal addr : natural range 0 to N - 1;
    signal sample_no : natural range 0 to SAMPLE_COUNT - 1;
    signal slot : natural range 0 to COLORS - 1;
    signal iteration : positive range 1 to ITERATIONS;
    signal render, frame_uses_seeds, palette_valid, published_uses_seeds : boolean;
    signal centers, published, seed_shadow, committed_seeds, pending_seeds : frame_palette;
    signal seed_bank_valid : boolean;
    signal config_pending, pending_uses_seeds : boolean;
    signal seed_written : std_logic_vector(0 to COLORS - 1);
    signal samples : palette(0 to SAMPLE_COUNT - 1);
    signal closest : weights;
    signal total, ticket : natural range 0 to SAMPLE_COUNT * MAX_DISTANCE;
    signal fraction : natural range 0 to 255;
    signal sums : sum_bank;
    signal counts : count_bank;
    signal remainder_rgb : sums3;
    signal quotient_rgb : byte_triplet;
    signal divisor : accumulator;
    signal quotient_bit : natural range 0 to 7;
    signal write_enable : std_logic;
    signal write_address : natural range 0 to N - 1;
    signal write_word, word : std_logic_vector(23+EXTRA_BITS downto 0);
    signal held : channel;

    -- Up to 30 simultaneous RGB distances. A balanced reduction retains the
    -- lower numbered slot on ties. Padding slots can never win.
    function nearest(c : rgb8; p : frame_palette) return natural is
        type candidate is record
            norm : natural range 0 to MAX_DISTANCE + 1;
            index : natural range 0 to 31;
        end record;
        type candidates is array(0 to 31) of candidate;
        variable tree : candidates := (others => (MAX_DISTANCE + 1, 0));
    begin
        for k in p'range loop
            tree(k) := (distance(c, p(k)), k);
        end loop;
        for level in 0 to 4 loop
            for i in 0 to 2 ** (4 - level) - 1 loop
                if tree(2 * i + 1).norm < tree(2 * i).norm then
                    tree(i) := tree(2 * i + 1);
                else
                    tree(i) := tree(2 * i);
                end if;
            end loop;
        end loop;
        return tree(0).index;
    end function;
begin
    input_ready <= '1' when state = capture and rst_n = '1' else '0';
    dst <= held;

    -- Shadow writes are independent of capture, training and quantization.
    -- The read port only exposes the last complete palette. Seeds take effect
    -- on an accepted SOF following the last shadow write.
    palette_io : process(clk)
        variable next_written : std_logic_vector(seed_written'range);
    begin
        if rising_edge(clk) then
            readback <= (others => '0');
            if rst_n = '0' then
                seed_written <= (others => '0');
                seed_bank_valid <= false;
            else
                if wr_index >= 1 and wr_index <= COLORS then
                    seed_shadow(wr_index - 1) <= unpack(seed_data);
                    next_written := seed_written;
                    next_written(wr_index - 1) := '1';
                    if (and next_written) = '1' then
                        -- Activate only complete seed sets. An intervening SOF
                        -- continues using the preceding committed seed set.
                        committed_seeds <= seed_shadow;
                        committed_seeds(wr_index - 1) <= unpack(seed_data);
                        seed_bank_valid <= true;
                        seed_written <= (others => '0');
                    else
                        seed_written <= next_written;
                    end if;
                end if;
                if rd_index >= 1 and rd_index <= COLORS and palette_valid then
                    readback <= x"00" & pack(published(rd_index - 1));
                elsif rd_index = 250 then
                    if palette_valid then readback(0) <= '1'; end if;
                    if published_uses_seeds then readback(1) <= '1'; end if;
                    if seed_bank_valid then readback(2) <= '1'; end if;
                end if;
            end if;
        end if;
    end process;

    -- Stage each write by one clock, including the final sample. The first
    -- training read occurs after that final write has completed. Keeping
    -- the array out of reset and separating RAM access from control allows
    -- FPGA synthesis tools to recognize the synchronous memory.
    frame_store : process(clk)
        variable ram : memory;
    begin
        if rising_edge(clk) then
            if state = read_pixel or state = grade_read then word <= ram(addr); end if;
            if write_enable = '1' then ram(write_address) := write_word; end if;
        end if;
    end process;

    engine : process(clk)
        variable left, above : q4;
        variable rows : row_t;
        variable c, color : rgb8;
        variable d, idx, position, x, light, amount : natural;
        variable next_quotient : byte_triplet;
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                state <= capture;
                addr <= 0;
                olive_pixels <= 0;
                held <= CHANNEL_ZERO;
                palette_valid <= false;
                published_uses_seeds <= false;
                frame_uses_seeds <= false;
                config_pending <= false;
                write_enable <= '0';
            else
                write_enable <= '0';
                -- A prefilter may delay the pixel SOF. Its input handshake can
                -- snapshot this frame's configuration before the pixels arrive.
                if frame_config_strobe = '1' then
                    pending_seeds <= committed_seeds;
                    pending_uses_seeds <= seed_select = 1 and seed_bank_valid;
                    config_pending <= true;
                end if;
                case state is
                when capture =>
                    if src.valid = '1' and (addr /= 0 or src.sof = '1') then
                        position := addr;
                        if src.sof = '1' then
                            position := 0;
                            config_pending <= false;
                            if config_pending and frame_config_strobe = '0' then
                                frame_uses_seeds <= pending_uses_seeds;
                                if pending_uses_seeds then centers <= pending_seeds; end if;
                            else
                                frame_uses_seeds <= seed_select = 1 and seed_bank_valid;
                                if seed_select = 1 and seed_bank_valid then
                                    centers <= committed_seeds;
                                end if;
                            end if;
                        end if;
                        c := unpack(src.red(9 downto 2) & src.green(9 downto 2) & src.blue(9 downto 2));
                        if CARTOON then
                            light := luma(c);
                            x := position mod W;
                            left := smooth(c, left, x = 0);
                            c := rgb(left);
                            if position < W then
                                above := (16 * c(0), 16 * c(1), 16 * c(2));
                            else
                                above := smooth(c, rows(x), false);
                            end if;
                            rows(x) := above;
                            -- The calibrated grade assumes substantial yellow/olive chroma.
                            if c(1)-c(2)>15 and c(1)-c(2)>c(0)-c(1)+8 then
                                olive_pixels <= olive_pixels+1;
                            end if;
                            c := rgb(above);
                            write_word(write_word'high downto 24) <= std_logic_vector(to_unsigned(light,EXTRA_BITS));

                        end if;
                        write_enable <= '1';
                        write_address <= position;
                        write_word(23 downto 0) <= pack(c);
                        -- Ensure even the final partial stratum has a sample.
                        if position mod STRIDE = 0 or
                           position mod STRIDE = ((position / STRIDE) * 97 + 17) mod STRIDE then
                            samples(position / STRIDE) <= c;
                        end if;
                        if position = N - 1 then
                            if CARTOON then state <= flush_capture; else state <= initialize; end if;
                        else addr <= position + 1;
                        end if;
                    end if;

                when flush_capture =>
                    use_portrait_profile <= olive_pixels > N/8;
                    olive_pixels <= 0;
                    addr <= 0;
                    state <= grade_read;
                when grade_read =>
                    state <= grade_write;
                when grade_write =>
                    c := unpack(word(23 downto 0));
                    if use_portrait_profile then
                        c := grade_pixel(c,to_integer(unsigned(word(word'high downto 24))));
                    else
                        c := neutral_scene_grade(c);
                    end if;
                    write_enable <= '1';
                    write_address <= addr;
                    write_word(23 downto 0) <= pack(c);
                    if addr mod STRIDE = 0 or addr mod STRIDE = ((addr / STRIDE)*97+17) mod STRIDE then
                        samples(addr/STRIDE) <= c;
                    end if;
                    if addr=N-1 then state <= initialize;
                    else addr <= addr+1; state <= grade_read; end if;

                when initialize =>
                    slot <= 0;
                    iteration <= 1;
                    render <= false;
                    if frame_uses_seeds then
                        state <= clear_sums;
                    else
                        centers(0) <= samples(SAMPLE_COUNT / 2);
                        sample_no <= 0;
                        fraction <= 157;
                        total <= 0;
                        if COLORS = 1 then state <= clear_sums;
                        else state <= weigh_sample;
                        end if;
                    end if;

                when weigh_sample =>
                    d := distance(samples(sample_no), centers(slot));
                    if slot /= 0 then d := minimum(d, closest(sample_no)); end if;
                    closest(sample_no) <= d;
                    amount := total + d;
                    if sample_no = SAMPLE_COUNT - 1 then
                        -- Compute a deterministic, distance-weighted choice without overflow.
                        ticket <= (amount / 256) * fraction + ((amount mod 256) * fraction) / 256;
                        fraction <= (fraction + 97) mod 256;
                        sample_no <= 0;
                        state <= pick_sample;
                    else
                        total <= amount;
                        sample_no <= sample_no + 1;
                    end if;

                when pick_sample =>
                    if COLORS = 1 then
                        state <= clear_sums;
                    elsif ticket < closest(sample_no) or sample_no = SAMPLE_COUNT - 1 then
                        centers(slot + 1) <= samples(sample_no);
                        slot <= slot + 1;
                        total <= 0;
                        sample_no <= 0;
                        if slot = COLORS - 2 then state <= clear_sums;
                        else state <= weigh_sample;
                        end if;
                    else
                        ticket <= ticket - closest(sample_no);
                        sample_no <= sample_no + 1;
                    end if;

                when clear_sums =>
                    sums <= (others => (others => (others => '0')));
                    counts <= (others => 0);
                    addr <= 0;
                    state <= read_pixel;

                when read_pixel =>
                    state <= classify;

                when classify =>
                    c := unpack(word(23 downto 0));
                    idx := nearest(c, centers);
                    if render then
                        color := centers(idx);
                        held <= CHANNEL_ZERO;
                        held.valid <= '1';
                        held.red <= std_logic_vector(to_unsigned(color(0) * 4, 10));
                        held.green <= std_logic_vector(to_unsigned(color(1) * 4, 10));
                        held.blue <= std_logic_vector(to_unsigned(color(2) * 4, 10));
                        held.xcnt <= addr mod W;
                        held.ycnt <= addr / W;
                        if addr = 0 then held.sof <= '1'; end if;
                        if addr mod W = W - 1 then held.eol <= '1'; end if;
                        if addr = N - 1 then held.eof <= '1'; end if;
                        state <= send;
                    else
                        for ch in 0 to 2 loop
                            sums(idx)(ch) <= sums(idx)(ch) + c(ch);
                        end loop;
                        counts(idx) <= counts(idx) + 1;
                        if addr = N - 1 then
                            slot <= 0;
                            state <= start_mean;
                        else
                            addr <= addr + 1;
                            state <= read_pixel;
                        end if;
                    end if;

                when start_mean =>
                    -- Eight restoring division steps produce the exact rounded
                    -- byte mean for each channel using compares and subtracts.
                    if counts(slot) = 0 then
                        state <= next_center;
                    else
                        for ch in 0 to 2 loop
                            remainder_rgb(ch) <= sums(slot)(ch) + counts(slot) / 2;
                        end loop;
                        divisor <= shift_left(to_unsigned(counts(slot), divisor'length), 7);
                        quotient_rgb <= (others => (others => '0'));
                        quotient_bit <= 7;
                        state <= divide_mean;
                    end if;

                when divide_mean =>
                    next_quotient := quotient_rgb;
                    for ch in 0 to 2 loop
                        if remainder_rgb(ch) >= divisor then
                            next_quotient(ch)(quotient_bit) := '1';
                            remainder_rgb(ch) <= remainder_rgb(ch) - divisor;
                        end if;
                    end loop;
                    quotient_rgb <= next_quotient;
                    if quotient_bit = 0 then
                        for ch in 0 to 2 loop
                            centers(slot)(ch) <= to_integer(next_quotient(ch));
                        end loop;
                        state <= next_center;
                    else
                        divisor <= shift_right(divisor, 1);
                        quotient_bit <= quotient_bit - 1;
                    end if;

                when next_center =>
                    if slot < COLORS - 1 then
                        slot <= slot + 1;
                        state <= start_mean;
                    elsif iteration < ITERATIONS then
                        iteration <= iteration + 1;
                        state <= clear_sums;
                    else
                        state <= publish;
                    end if;

                when publish =>
                    published <= centers;
                    published_uses_seeds <= frame_uses_seeds;
                    palette_valid <= true;
                    render <= true;
                    addr <= 0;
                    state <= read_pixel;

                when send =>
                    if output_ready = '1' then
                        held <= CHANNEL_ZERO;
                        if addr = N - 1 then
                            addr <= 0;
                            state <= capture;
                        else
                            addr <= addr + 1;
                            state <= read_pixel;
                        end if;
                    end if;
                end case;
            end if;
        end if;
    end process;
end architecture;
