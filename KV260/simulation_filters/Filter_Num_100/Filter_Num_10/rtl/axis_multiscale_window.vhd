library ieee;
use ieee.std_logic_1164.all;

package video_tap_layout is
  type offsets_t is array (natural range <>) of integer;
end package;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.pic2_types.all;
use work.video_tap_layout.all;

-- One raster scheduler and one raw RGB888 column history service a set of
-- statically selected offsets. Offsets are relative to the output centre.
-- Tap i occupies lane i, starting at the least significant end of its bus.
-- Hold active dimensions (1..G_WIDTH, 1..G_HEIGHT) through the frame drain.
-- Both nonempty coordinate lists are paired and zero-based.
entity axis_multiscale_window is
  generic (
    G_WIDTH, G_HEIGHT : positive;
    G_MAX_RADIUS : positive := 6;
    G_RGB_X : offsets_t := (0 => 0);
    G_RGB_Y : offsets_t := (0 => 0);
    G_LUMA_X : offsets_t := (0 => 0);
    G_LUMA_Y : offsets_t := (0 => 0)
  );
  port (
    aclk, aresetn : in std_logic;
    active_width, active_height : in std_logic_vector(15 downto 0);
    s_axis_tdata : in std_logic_vector(23 downto 0);
    s_axis_tvalid : in std_logic;
    s_axis_tready : out std_logic;
    s_axis_tuser, s_axis_tlast : in std_logic;
    m_rgb : out std_logic_vector(24*G_RGB_X'length-1 downto 0);
    m_luma : out std_logic_vector(8*G_LUMA_X'length-1 downto 0);
    m_valid : out std_logic;
    m_ready : in std_logic;
    m_sof, m_eol : out std_logic
  );
end entity;

architecture rtl of axis_multiscale_window is
  -- A minimum virtual margin of two columns separates the registered RAM
  -- write from the next line's read at the same address, even with width=1.
  constant RADIUS : positive := largest(2,G_MAX_RADIUS);
  constant ROWS : positive := 2*RADIUS;
  constant HISTORY_BITS : positive := 24*ROWS;
  constant BANK_BITS : positive := 72;
  constant RGB_LAST : natural := G_RGB_X'length-1;
  constant LUMA_LAST : natural := G_LUMA_X'length-1;
  subtype pixel_bits_t is std_logic_vector(23 downto 0);
  type row_taps_t is array (natural range <>) of pixel_bits_t;

  function horizontal_delay(vertical_age : natural) return integer is
    variable max_delay : integer := -1;
  begin
    for i in G_RGB_X'range loop
      if RADIUS-G_RGB_Y(i)=vertical_age then
        max_delay := largest(max_delay,RADIUS-G_RGB_X(i));
      end if;
    end loop;
    for i in G_LUMA_X'range loop
      if RADIUS-G_LUMA_Y(i)=vertical_age then
        max_delay := largest(max_delay,RADIUS-G_LUMA_X(i));
      end if;
    end loop;
    return max_delay;
  end function;

  signal width, height : natural range 0 to 65535;
  signal x_req, x_pipe : natural range 0 to G_WIDTH+RADIUS-1 := 0;
  signal y_req, y_pipe : natural range 0 to G_HEIGHT+RADIUS-1 := 0;
  signal in_frame, issue, advance, pending, valid_q : std_logic := '0';
  signal pixel_pipe, current_pixel : pixel_bits_t;
  signal read_history, next_history, write_data : std_logic_vector(HISTORY_BITS-1 downto 0);
  signal read_enable, write_enable, write_valid : std_logic := '0';
  signal read_addr, write_addr : natural range 0 to G_WIDTH-1 := 0;
begin
  assert G_RGB_X'low=0 and G_RGB_Y'low=0 and G_RGB_X'high=G_RGB_Y'high and
         G_LUMA_X'low=0 and G_LUMA_Y'low=0 and G_LUMA_X'high=G_LUMA_Y'high
    report "Tap coordinates must have paired zero-based index ranges" severity failure;

  width <= to_integer(unsigned(active_width));
  height <= to_integer(unsigned(active_height));
  advance <= not valid_q or m_ready;
  in_frame <= '1' when x_req < width and y_req < height else '0';
  s_axis_tready <= aresetn and advance and in_frame;
  issue <= not in_frame or s_axis_tvalid;
  current_pixel <= pixel_pipe when y_pipe < height else read_history(23 downto 0);
  next_history(23 downto 0) <= current_pixel;

  prior_rows : for age in 1 to ROWS-1 generate
    next_history(24*age+23 downto 24*age) <= current_pixel when y_pipe=0
        else read_history(24*age-1 downto 24*(age-1));
  end generate;

  read_enable <= aresetn and advance and issue when x_req < width else '0';
  write_enable <= aresetn and advance and pending when x_pipe < width else '0';

  register_write : process(aclk)
  begin
    if rising_edge(aclk) then
      write_valid <= write_enable;
      if write_enable='1' then
        write_data <= next_history;
        write_addr <= x_pipe;
      end if;
    end if;
  end process;

  banks : for b in 0 to (HISTORY_BITS-1)/BANK_BITS generate
    constant LO : natural := b*BANK_BITS;
    constant HI : natural := smallest(LO+BANK_BITS,HISTORY_BITS)-1;
    subtype word_t is std_logic_vector(HI-LO downto 0);
    type ram_t is array (0 to G_WIDTH-1) of word_t;
    signal ram : ram_t;
    attribute ram_style : string;
    attribute ram_style of ram : signal is "ultra";
  begin
    process(aclk)
    begin
      if rising_edge(aclk) then
        if write_valid='1' and aresetn='1' then
          ram(write_addr) <= write_data(HI downto LO);
        end if;
        if read_enable='1' then
          read_history(HI downto LO) <= ram(read_addr);
        end if;
      end if;
    end process;
  end generate;

  -- Instantiate horizontal shifts only on requested rows and only as far as
  -- the most distant requested column on each row.
  row_lines : for age in 0 to ROWS generate
    used : if horizontal_delay(age)>=0 generate
      constant MAX_DELAY : natural := horizontal_delay(age);
      signal taps : row_taps_t(0 to MAX_DELAY) := (others => (others => '0'));
      signal column_value : pixel_bits_t;
    begin
      newest : if age=0 generate
        column_value <= current_pixel;
      end generate;
      earlier : if age>0 generate
        column_value <= current_pixel when y_pipe=0
                        else read_history(24*age-1 downto 24*(age-1));
      end generate;
      shift : process(aclk)
        variable sample : pixel_bits_t;
      begin
        if rising_edge(aclk) then
          if aresetn='1' and advance='1' and pending='1' then
            if x_pipe >= width then sample := taps(0);
            else sample := column_value;
            end if;
            taps(0) <= sample;
            for d in 1 to MAX_DELAY loop
              if x_pipe=0 then taps(d) <= sample;
              else taps(d) <= taps(d-1);
              end if;
            end loop;
          end if;
        end if;
      end process;
      rgb : for i in 0 to RGB_LAST generate
        emit : if RADIUS-G_RGB_Y(i)=age generate
          m_rgb(24*i+23 downto 24*i) <= taps(RADIUS-G_RGB_X(i));
        end generate;
      end generate;
      luminances : for i in 0 to LUMA_LAST generate
        emit : if RADIUS-G_LUMA_Y(i)=age generate
          signal p : pixel_bits_t;
        begin
          p <= taps(RADIUS-G_LUMA_X(i));
          m_luma(8*i+7 downto 8*i) <= std_logic_vector(to_unsigned(luma(unpack(to_integer(unsigned(p)))),8));
        end generate;
      end generate;
    end generate;
  end generate;

  rgb_bounds : for i in 0 to RGB_LAST generate
    assert G_RGB_X(i)>=-G_MAX_RADIUS and G_RGB_X(i)<=G_MAX_RADIUS and
           G_RGB_Y(i)>=-G_MAX_RADIUS and G_RGB_Y(i)<=G_MAX_RADIUS
      report "RGB tap exceeds G_MAX_RADIUS" severity failure;
  end generate;
  luma_bounds : for i in 0 to LUMA_LAST generate
    assert G_LUMA_X(i)>=-G_MAX_RADIUS and G_LUMA_X(i)<=G_MAX_RADIUS and
           G_LUMA_Y(i)>=-G_MAX_RADIUS and G_LUMA_Y(i)<=G_MAX_RADIUS
      report "Luma tap exceeds G_MAX_RADIUS" severity failure;
  end generate;

  raster : process(aclk)
  begin
    if rising_edge(aclk) then
      if aresetn='0' then
        x_req<=0; y_req<=0; read_addr<=0; pending<='0'; valid_q<='0'; m_sof<='0'; m_eol<='0';
      elsif advance='1' then
        valid_q<='0'; m_sof<='0'; m_eol<='0';
        if pending='1' and x_pipe>=RADIUS and y_pipe>=RADIUS then
          valid_q <= '1';
          if x_pipe=RADIUS and y_pipe=RADIUS then m_sof<='1'; end if;
          if x_pipe=width+RADIUS-1 then m_eol<='1'; end if;
        end if;
        pending <= issue;
        if issue='1' then
          x_pipe <= x_req; y_pipe <= y_req; pixel_pipe <= s_axis_tdata;
          -- synthesis translate_off
          if in_frame='1' then
            assert (s_axis_tuser='1') = (x_req=0 and y_req=0) report "Unexpected SOF" severity failure;
            assert (s_axis_tlast='1') = (x_req=width-1) report "Unexpected EOL" severity failure;
          end if;
          -- synthesis translate_on
          -- Keep a separately registered physical RAM address. Virtual border
          -- columns above G_WIDTH never reach even an inactive RAM port.
          if x_req=width+RADIUS-1 then
            x_req <= 0; read_addr <= 0;
            if y_req=height+RADIUS-1 then y_req<=0;
            else y_req<=y_req+1;
            end if;
          else
            x_req <= x_req+1;
            if x_req<G_WIDTH-1 then read_addr <= x_req+1;
            else read_addr <= 0;
            end if;
          end if;
        end if;
      end if;
    end if;
  end process;
  m_valid <= valid_q;
end architecture;
