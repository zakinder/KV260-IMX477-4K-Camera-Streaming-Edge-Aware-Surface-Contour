-- The runner compiles the original Filter_Num_10 surface pass into "baseline".
-- Every clock is compared, including valid but stalled output and reset recovery.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library baseline;
use std.env.all;

entity tb_surface_equivalence is
  generic (
    G_WIDTH     : positive := 37;
    G_HEIGHT    : positive := 17;
    G_SPACING   : positive := 1;
    G_TOLERANCE : natural  := 20
  );
end entity;

architecture verify of tb_surface_equivalence is
  constant FRAME_SIZE : positive := G_WIDTH * G_HEIGHT;
  constant COUNT : positive := 12 * FRAME_SIZE;
  constant WIDTH : std_logic_vector(15 downto 0) := std_logic_vector(to_unsigned(G_WIDTH, 16));
  constant HEIGHT : std_logic_vector(15 downto 0) := std_logic_vector(to_unsigned(G_HEIGHT, 16));
  type output_t is record
    input_ready, valid, sof, eol : std_logic;
    data : std_logic_vector(23 downto 0);
  end record;
  signal ref, dut : output_t;
  signal clk : std_logic := '0';
  signal reset_n, valid, sof, eol, ready : std_logic := '0';
  signal data : std_logic_vector(23 downto 0) := (others => '0');

  function lfsr(value : unsigned(31 downto 0)) return unsigned is
  begin
    return value(30 downto 0) & (value(31) xor value(21) xor value(1) xor value(0));
  end;

  function color(index : natural; noise : unsigned) return std_logic_vector is
    constant x : natural := index mod G_WIDTH;
    constant y : natural := (index / G_WIDTH) mod G_HEIGHT;
  begin
    case (index / FRAME_SIZE) mod 6 is
      when 0 => return x"000000";
      when 1 => return x"ffffff";
      when 2 =>
        if (x+y) mod 2 = 0 then return x"2975dd"; else return x"e17402"; end if;
      when 3 =>
        return std_logic_vector(to_unsigned((x*19+y*41) mod 256,8)) &
               std_logic_vector(to_unsigned((x*29+y*47) mod 256,8)) &
               std_logic_vector(to_unsigned((x*17+y*43) mod 256,8));
      when 4 =>
        if x mod 7 = 0 and y mod 5 = 0 then return x"f01050"; else return x"807070"; end if;
      when others => return std_logic_vector(noise(23 downto 0));
    end case;
  end;
begin
  clk <= not clk after 5 ns;
  original : entity baseline.axis_surface_pass
    generic map (G_WIDTH, G_HEIGHT, G_SPACING, G_TOLERANCE)
    port map (clk, reset_n, WIDTH, HEIGHT, data, valid, ref.input_ready, sof, eol,
              ref.data, ref.valid, ready, ref.sof, ref.eol);
  revised : entity work.axis_surface_pass
    generic map (G_WIDTH, G_HEIGHT, G_SPACING, G_TOLERANCE)
    port map (clk, reset_n, WIDTH, HEIGHT, data, valid, dut.input_ready, sof, eol,
              dut.data, dut.valid, ready, dut.sof, dut.eol);

  check_and_drive : process
    variable cycle, sent, received, blocked, drained : natural := 0;
    variable source_rng, sink_rng : unsigned(31 downto 0) := x"894ef351";
    variable interrupted, accepted : boolean := false;
  begin
    wait until falling_edge(clk);
    reset_n <= '1';
    loop
      wait until rising_edge(clk);
      cycle := cycle + 1;
      assert cycle < 1000000 report "Timed out waiting for all frames" severity failure;
      if reset_n = '0' then
        sent := 0;
        received := 0;
        accepted := false;
      else
        assert dut.input_ready = ref.input_ready and dut.valid = ref.valid and
               dut.sof = ref.sof and dut.eol = ref.eol
          report "Handshake or marker mismatch on cycle " & natural'image(cycle) severity failure;
        if ref.valid = '1' then
          assert dut.data = ref.data report "RGB mismatch on cycle " & natural'image(cycle) &
            ", original " & to_hstring(ref.data) & ", revised " & to_hstring(dut.data) severity failure;
          if ready = '1' then
            assert (ref.sof = '1') = (received mod FRAME_SIZE = 0)
              report "SOF outside the first pixel" severity failure;
            assert (ref.eol = '1') = (received mod G_WIDTH = G_WIDTH-1)
              report "EOL outside the last column" severity failure;
            received := received + 1;
            assert received <= COUNT report "Extra output transfer" severity failure;
          else
            blocked := blocked + 1;
          end if;
        end if;
        accepted := valid = '1' and ref.input_ready = '1';
        if accepted then sent := sent + 1; end if;
        if received = COUNT then
          drained := drained + 1;
          if drained = 50 then
            assert sent = received and blocked > 0 severity failure;
            report "PASS " & positive'image(G_WIDTH) & "x" & positive'image(G_HEIGHT) &
              " spacing=" & positive'image(G_SPACING) & " tolerance=" & natural'image(G_TOLERANCE) &
              " cycles=" & natural'image(cycle) & " pixels=" & natural'image(received) &
              " blocked=" & natural'image(blocked);
            finish;
          end if;
        end if;
      end if;

      wait until falling_edge(clk);
      sink_rng := lfsr(sink_rng);
      source_rng := lfsr(lfsr(source_rng));
      ready <= '0' when cycle mod 79 < 20 or sink_rng(2 downto 1) = "00" else '1';
      if not interrupted and sent >= (FRAME_SIZE+1)/2 then
        interrupted := true;
        reset_n <= '0';
        valid <= '0';
        sof <= '0';
        eol <= '0';
      else
        reset_n <= '1';
        -- Hold the complete source transfer until it has been accepted.
        if valid = '0' or accepted then
          if sent < COUNT and source_rng(4 downto 3) /= "00" then
            valid <= '1';
            data <= color(sent, source_rng);
            sof <= '1' when sent mod FRAME_SIZE = 0 else '0';
            eol <= '1' when sent mod G_WIDTH = G_WIDTH-1 else '0';
          else
            valid <= '0';
            sof <= '0';
            eol <= '0';
          end if;
        end if;
      end if;
    end loop;
  end process;
end architecture;
