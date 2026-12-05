--------------------------------------------------------------------------------
-- File        : window_gen_nxn.vhd
-- Description : Streaming (2R+1)x(2R+1) window generator (R=1 -> 3x3, R=2 -> 5x5)
--               with exact clamp-to-edge replication on all four frame edges
--               plus autonomous horizontal and vertical border flush.
-- Latency     : R * (IMG_WIDTH + H_BLANK) + R + 2 clock cycles (SOF to SOF).
-- Constraints : IMG_WIDTH >= 4, IMG_HEIGHT >= 4, H_BLANK >= R, V_BLANK >= 8 lines.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.painterly_matte_pkg.all;

entity window_gen_nxn is
  generic (
    IMG_WIDTH      : positive := 2048;
    IMG_HEIGHT     : positive := 1152;
    MAX_LINE_WIDTH : positive := 2048;
    RADIUS         : positive := 2;      -- 1 for 3x3, 2 for 5x5
    H_BLANK_FLUSH  : positive := 8       -- >= 2 idle cycles between bottom-flush rows
  );
  port (
    clk     : in  std_logic;
    rst_l   : in  std_logic;
    i_rgb   : in  rgb_stream_t;
    o_valid : out std_logic;
    o_sof   : out std_logic;
    o_eol   : out std_logic;
    o_eof   : out std_logic;
    o_win   : out rgb24_array_t(0 to (2 * RADIUS + 1) * (2 * RADIUS + 1) - 1)
  );
end entity;

architecture rtl of window_gen_nxn is

  constant N_DIM  : positive := 2 * RADIUS + 1;
  constant NUM_LB : positive := 2 * RADIUS;
  constant ADDR_W : positive := clog2(MAX_LINE_WIDTH);

  type slv24_arr_t is array (0 to NUM_LB - 1) of slv24_t;
  type sr_2d_t     is array (0 to N_DIM - 1, 0 to N_DIM - 1) of rgb24_t;

  -- Input and vertical bottom-flush coordinate FSM registers
  signal in_row        : unsigned(12 downto 0) := (others => '0');
  signal in_col        : unsigned(ADDR_W - 1 downto 0) := (others => '0');
  signal vflush_active : std_logic := '0';
  signal vflush_wait   : unsigned(7 downto 0) := (others => '0');
  signal vflush_row    : unsigned(12 downto 0) := (others => '0');
  signal vflush_col    : unsigned(ADDR_W - 1 downto 0) := (others => '0');

  -- Combinational Stage 0 request signals driving BRAM read ports
  signal req_valid  : std_logic;
  signal req_vflush : std_logic;
  signal req_row    : unsigned(12 downto 0);
  signal req_col    : unsigned(ADDR_W - 1 downto 0);
  signal req_px     : rgb24_t;

  -- Stage 1 registers (aligned with 1-cycle BRAM synchronous read output)
  signal s1_valid     : std_logic := '0';
  signal s1_is_vflush : std_logic := '0';
  signal s1_row       : unsigned(12 downto 0) := (others => '0');
  signal s1_col       : unsigned(ADDR_W - 1 downto 0) := (others => '0');
  signal s1_px        : rgb24_t := RGB24_ZERO;

  -- BRAM line buffer interfaces
  signal lb_wr_data : slv24_arr_t;
  signal lb_rd_data : slv24_arr_t;

  -- Horizontal N x N shift register and right-border flush counter
  signal sr             : sr_2d_t := (others => (others => RGB24_ZERO));
  signal hflush_cnt     : unsigned(3 downto 0) := (others => '0');
  signal hflush_out_row : unsigned(12 downto 0) := (others => '0');

  -- Output registers
  signal out_valid_r : std_logic := '0';
  signal out_sof_r   : std_logic := '0';
  signal out_eol_r   : std_logic := '0';
  signal out_eof_r   : std_logic := '0';
  signal out_win_r   : rgb24_array_t(0 to N_DIM * N_DIM - 1) := (others => RGB24_ZERO);

begin

  -- Combinational Stage 0 request multiplexer (active stream vs virtual bottom flush)
  process(i_rgb, in_row, in_col, vflush_active, vflush_wait, vflush_row, vflush_col)
  begin
    req_valid  <= '0';
    req_vflush <= '0';
    req_row    <= (others => '0');
    req_col    <= (others => '0');
    req_px     <= RGB24_ZERO;

    if i_rgb.valid = '1' then
      req_valid  <= '1';
      req_vflush <= '0';
      if i_rgb.sof = '1' then
        req_row <= (others => '0');
        req_col <= (others => '0');
      else
        req_row <= in_row;
        req_col <= in_col;
      end if;
      req_px.r <= i_rgb.red;
      req_px.g <= i_rgb.green;
      req_px.b <= i_rgb.blue;
    elsif vflush_active = '1' and vflush_wait = 0 then
      req_valid  <= '1';
      req_vflush <= '1';
      req_row    <= vflush_row;
      req_col    <= vflush_col;
      req_px     <= RGB24_ZERO;
    end if;
  end process;

  -- Combinational BRAM write-data formation from Stage 1 aligned data
  process(s1_is_vflush, s1_row, s1_px, lb_rd_data)
    variable cur_slv : slv24_t;
  begin
    if s1_is_vflush = '1' then
      cur_slv := lb_rd_data(0); -- Clamp bottom to last active row H-1
    else
      cur_slv := pack_rgb24(s1_px);
    end if;

    if s1_row = 0 then
      -- Top-border clamp: row 0 overwrites all line buffers (zero stale inter-frame state)
      for k in 0 to NUM_LB - 1 loop
        lb_wr_data(k) <= cur_slv;
      end loop;
    else
      lb_wr_data(0) <= cur_slv;
      for k in 1 to NUM_LB - 1 loop
        lb_wr_data(k) <= lb_rd_data(k - 1);
      end loop;
    end if;
  end process;

  -- Instantiate (N-1) Simple Dual-Port BRAM line buffers
  gen_lb : for k in 0 to NUM_LB - 1 generate
    u_lb : entity work.line_buffer_sdp_bram
      generic map (
        DATA_WIDTH => 24,
        DEPTH      => MAX_LINE_WIDTH,
        ADDR_WIDTH => ADDR_W
      )
      port map (
        clk       => clk,
        i_wr_en   => s1_valid,
        i_wr_addr => s1_col,
        i_wr_data => lb_wr_data(k),
        i_rd_en   => req_valid,
        i_rd_addr => req_col,
        o_rd_data => lb_rd_data(k)
      );
  end generate;

  -- Main synchronous pipeline and border-clamping FSM
  process(clk)
    variable cur_row_v  : unsigned(12 downto 0);
    variable cur_col_v  : unsigned(ADDR_W - 1 downto 0);
    variable cur_px_v   : rgb24_t;
    variable col_taps_v : rgb24_array_t(0 to N_DIM - 1);
    variable next_sr_v  : sr_2d_t;
    variable out_y_v    : unsigned(12 downto 0);
    variable out_x_v    : unsigned(ADDR_W - 1 downto 0);
  begin
    if rising_edge(clk) then
      if rst_l = '0' then
        in_row         <= (others => '0');
        in_col         <= (others => '0');
        vflush_active  <= '0';
        vflush_wait    <= (others => '0');
        vflush_row     <= (others => '0');
        vflush_col     <= (others => '0');
        s1_valid       <= '0';
        s1_is_vflush   <= '0';
        s1_row         <= (others => '0');
        s1_col         <= (others => '0');
        s1_px          <= RGB24_ZERO;
        sr             <= (others => (others => RGB24_ZERO));
        hflush_cnt     <= (others => '0');
        hflush_out_row <= (others => '0');
        out_valid_r    <= '0';
        out_sof_r      <= '0';
        out_eol_r      <= '0';
        out_eof_r      <= '0';
        out_win_r      <= (others => RGB24_ZERO);
      else
        -- Stage 0: Update input / bottom-flush counters and latch Stage 1
        if i_rgb.valid = '1' then
          if i_rgb.sof = '1' then
            cur_row_v := (others => '0');
            cur_col_v := (others => '0');
          else
            cur_row_v := in_row;
            cur_col_v := in_col;
          end if;

          if cur_col_v = to_unsigned(IMG_WIDTH - 1, ADDR_W) then
            in_col <= (others => '0');
            if cur_row_v = to_unsigned(IMG_HEIGHT - 1, 13) then
              in_row        <= (others => '0');
              vflush_active <= '1';
              vflush_wait   <= to_unsigned(H_BLANK_FLUSH, 8);
              vflush_row    <= to_unsigned(IMG_HEIGHT, 13);
              vflush_col    <= (others => '0');
            else
              in_row <= cur_row_v + 1;
            end if;
          else
            in_col <= cur_col_v + 1;
          end if;
        elsif vflush_active = '1' then
          if vflush_wait > 0 then
            vflush_wait <= vflush_wait - 1;
          else
            if vflush_col = to_unsigned(IMG_WIDTH - 1, ADDR_W) then
              vflush_col <= (others => '0');
              if vflush_row = to_unsigned(IMG_HEIGHT + RADIUS - 1, 13) then
                vflush_active <= '0';
              else
                vflush_row  <= vflush_row + 1;
                vflush_wait <= to_unsigned(H_BLANK_FLUSH, 8);
              end if;
            else
              vflush_col <= vflush_col + 1;
            end if;
          end if;
        end if;

        s1_valid     <= req_valid;
        s1_is_vflush <= req_vflush;
        s1_row       <= req_row;
        s1_col       <= req_col;
        s1_px        <= req_px;

        -- Stage 1 -> Stage 2: Vertical column formation + horizontal shift reg
        next_sr_v   := sr;
        out_valid_r <= '0';
        out_sof_r   <= '0';
        out_eol_r   <= '0';
        out_eof_r   <= '0';

        if s1_valid = '1' then
          if s1_is_vflush = '1' then
            cur_px_v := unpack_rgb24(lb_rd_data(0));
          else
            cur_px_v := s1_px;
          end if;

          for k in 0 to NUM_LB - 1 loop
            col_taps_v(k) := unpack_rgb24(lb_rd_data(NUM_LB - 1 - k));
          end loop;
          col_taps_v(N_DIM - 1) := cur_px_v;

          if s1_row >= to_unsigned(RADIUS, 13) then
            out_y_v := s1_row - to_unsigned(RADIUS, 13);

            if s1_col = 0 then
              -- Left-border clamp: replicate col 0 across all N shift-reg slots
              for r in 0 to N_DIM - 1 loop
                for c in 0 to N_DIM - 1 loop
                  next_sr_v(r, c) := col_taps_v(r);
                end loop;
              end loop;
            else
              for r in 0 to N_DIM - 1 loop
                for c in 0 to N_DIM - 2 loop
                  next_sr_v(r, c) := sr(r, c + 1);
                end loop;
                next_sr_v(r, N_DIM - 1) := col_taps_v(r);
              end loop;
            end if;

            if s1_col >= to_unsigned(RADIUS, ADDR_W) then
              out_x_v     := s1_col - to_unsigned(RADIUS, ADDR_W);
              out_valid_r <= '1';
              if out_y_v = 0 and out_x_v = 0 then
                out_sof_r <= '1';
              end if;
            end if;

            if s1_col = to_unsigned(IMG_WIDTH - 1, ADDR_W) then
              hflush_cnt     <= to_unsigned(RADIUS, 4);
              hflush_out_row <= out_y_v;
            end if;
          end if;

        elsif hflush_cnt > 0 then
          -- Right-border clamp: shift left while duplicating rightmost column
          for r in 0 to N_DIM - 1 loop
            for c in 0 to N_DIM - 2 loop
              next_sr_v(r, c) := sr(r, c + 1);
            end loop;
            next_sr_v(r, N_DIM - 1) := sr(r, N_DIM - 1);
          end loop;

          out_valid_r <= '1';
          if hflush_cnt = 1 then
            out_eol_r <= '1';
            if hflush_out_row = to_unsigned(IMG_HEIGHT - 1, 13) then
              out_eof_r <= '1';
            end if;
          end if;
          hflush_cnt <= hflush_cnt - 1;
        end if;

        sr <= next_sr_v;
        for r in 0 to N_DIM - 1 loop
          for c in 0 to N_DIM - 1 loop
            out_win_r(r * N_DIM + c) <= next_sr_v(r, c);
          end loop;
        end loop;
      end if;
    end if;
  end process;

  o_valid <= out_valid_r;
  o_sof   <= out_sof_r;
  o_eol   <= out_eol_r;
  o_eof   <= out_eof_r;
  o_win   <= out_win_r;

end architecture;