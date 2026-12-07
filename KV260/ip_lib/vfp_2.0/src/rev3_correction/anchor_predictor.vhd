library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rev3_math.all;
use work.anchor_constants.all;

-- One transaction consists of 264 signed descriptor values in model order.
-- A single MAC is shared by all dense-layer outputs. This architecture is a
-- bit-exact baseline for verifying future parallel implementations.
entity anchor_predictor is
  port(clk,rst:in std_logic;
       feature_valid:in std_logic; feature_ready:out std_logic;
       feature_value:in signed(9 downto 0);
       result_valid:out std_logic; result_ready:in std_logic;
       result_rgb:out std_logic_vector(23 downto 0));
end;
architecture rtl of anchor_predictor is
  type phase is (load_features, start_sum, sum_terms, choose_best, emit);
  signal state:phase:=load_features;
  type activations is array(natural range <>) of integer range -4096 to 4095;
  signal data0:activations(0 to 263);
  signal data1:activations(0 to 159);
  signal data2:activations(0 to 127);
  signal data3:activations(0 to 74);
  signal layer:natural range 0 to 2:=0;
  signal tap:natural range 0 to 263:=0;
  signal neuron:natural range 0 to 159:=0;
  signal accumulator:integer range -134217728 to 134217727;
  signal best,second:natural range 0 to 71;
  signal output_word:std_logic_vector(23 downto 0);
  function clamp(value,lo,hi:integer) return integer is
  begin return max_int(lo,min_int(hi,value)); end;
  -- Arithmetic floor division, equivalent to Python's right shift for negatives.
  function rounded(v:integer; bits:natural) return integer is
  begin return to_integer(shift_right(to_signed(v+2**(bits-1),32),bits)); end;
begin
  feature_ready<='1' when state=load_features and rst='0' else '0';
  result_valid<='1' when state=emit and rst='0' else '0';
  result_rgb<=output_word;
  process(clk)
    variable value,product,last_tap,last_neuron,bits,lo,hi:integer;
    variable first_id,next_id,mix,shade,ch:integer;
  begin
    if rising_edge(clk) then
      if rst='1' then state<=load_features;layer<=0;tap<=0;neuron<=0;
      else
        case state is
        when load_features =>
          if feature_valid='1' then
            value:=(to_integer(feature_value)-k_center(tap))*k_gain(tap);
            data0(tap)<=clamp(rounded(value,7),-1024,1024);
            if tap=263 then tap<=0;neuron<=0;layer<=0;state<=start_sum;
            else tap<=tap+1;end if;
          end if;
        when start_sum =>
          case layer is
            when 0=>accumulator<=k_b0(neuron);
            when 1=>accumulator<=k_b1(neuron);
            when 2=>accumulator<=k_b2(neuron);
          end case;
          state<=sum_terms;
        when sum_terms =>
          bits:=10;lo:=0;hi:=1536;
          case layer is
          when 0 =>
            product:=data0(tap)*to_integer(k_w0(tap*160+neuron));last_tap:=263;last_neuron:=159;
          when 1 =>
            product:=data1(tap)*to_integer(k_w1(tap*128+neuron));last_tap:=159;last_neuron:=127;
          when 2 =>
            product:=data2(tap)*to_integer(k_w2(tap*75+neuron));last_tap:=127;last_neuron:=74;
            bits:=13;lo:=-4096;hi:=4095;
          end case;
          value:=accumulator+product;
          if tap=last_tap then
            value:=clamp(rounded(value,bits),lo,hi);
            case layer is
              when 0=>data1(neuron)<=value;
              when 1=>data2(neuron)<=value;
              when 2=>data3(neuron)<=value;
            end case;
            tap<=0;state<=start_sum;
            if neuron=last_neuron then
              neuron<=0;
              if layer=2 then state<=choose_best;best<=0;second<=1;
              else layer<=layer+1;end if;
            else neuron<=neuron+1;end if;
          else accumulator<=value;tap<=tap+1;end if;
        when choose_best =>
          first_id:=best;next_id:=second;
          if neuron=0 then
            if data3(1)>data3(0) then first_id:=1;next_id:=0;end if;
            neuron<=2;
          else
            if data3(neuron)>data3(first_id) then next_id:=first_id;first_id:=neuron;
            elsif data3(neuron)>data3(next_id) then next_id:=neuron;end if;
            if neuron<71 then neuron<=neuron+1;end if;
          end if;
          best<=first_id;second<=next_id;
          if neuron=71 then
            mix:=clamp(8-2*(data3(first_id)-data3(next_id)),0,8);
            for c in 0 to 2 loop
              shade:=((16-mix)*k_palette(3*first_id+c)+mix*k_palette(3*next_id+c)+8)/16;
              ch:=(5*shade+3*clamp(data3(72+c)+128,0,255)+4)/8;
              output_word(23-c*8 downto 16-c*8)<=std_logic_vector(to_unsigned(ch,8));
            end loop;
            state<=emit;
          end if;
        when emit =>
          if result_ready='1' then state<=load_features;tap<=0;end if;
        end case;
      end if;
    end if;
  end process;
end;
