library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.stroke_math_pkg.all;

entity tb_four_bands is end entity;
architecture test of tb_four_bands is
  type scores_t is array (natural range <>) of natural;
  constant D_RAW : scores_t := (2,3,4,5,6,7,8,9,10,11,17,18,2,2,8,9,10,17,18,18);
  constant CHROMA : scores_t := (0,0,0,0,0,0,0,0,0,0,0,0,24,84,0,0,0,0,0,84);
  constant SUPPORT : scores_t := (11,11,11,11,11,11,11,11,11,11,11,11,11,11,0,3,11,11,11,11);
  constant ISOLATED : std_logic_vector(0 to 19) := "00000000000000001110";
  constant EXPECTED : scores_t := (4537896,4537896,4340774,4340774,4274982,4078119,3815207,3618087,3420197,2893858,2893858,2367514,2893858,2893858,4011812,3485473,4866601,4866601,4866601,2367514);
  function p(r,g,b : natural) return rgb_t is
  begin return std_logic_vector(to_unsigned(65536*r+256*g+b,24));end;
begin
  process
    constant a : rgb_t:=p(48,48,48);
    constant b : rgb_t:=p(72,36,48);
    variable sampled : rgb9_t;
    variable observed : surface_observation_t;
    variable val : rgb_t;
  begin
    -- Equal-luminance, vertical chroma step: all rows [a,a,b]. The middle
    -- column equals the left flank, and the right-minus-left R-G gap is 36.
    sampled:=(a,a,b,a,a,b,a,a,b);
    observed:=observe_surface(color_strips(sampled));
    assert observed.target=a and observed.support=18 and observed.chroma=36 and observed.span=18 severity failure;
    -- Transpose exactly the same samples. The color result is orientation invariant.
    sampled:=(a,a,a,a,a,a,b,b,b);
    observed:=observe_surface(color_strips(sampled));
    assert observed.target=a and observed.support=18 and observed.chroma=36 and observed.span=18 severity failure;
    -- Equal luma distances on the two sides select the first flank for the target.
    -- Zero support keeps the target from pulling either neighboring region.
    for row in 0 to 2 loop
      sampled(3*row):=p(40,40,40);sampled(3*row+1):=p(60,60,60);sampled(3*row+2):=p(80,80,80);
    end loop;
    observed:=observe_surface(color_strips(sampled));
    assert observed.target=p(55,55,55) and observed.chroma=0 and observed.support=0 and observed.span=40 severity failure;
    -- Each input below has center RGB (36,32,26), median (80,72,44) and
    -- same-side target (55,55,41). Expected constants are independently
    -- calculated on the two sides of every threshold and for support vetoes.
    for i in D_RAW'range loop
      observed:=(target=>p(55,55,41),support=>SUPPORT(i),span=>24,chroma=>CHROMA(i));
      val:=reconstruct_surface(p(36,32,26),p(80,72,44),observed,D_RAW(i),0,4,6,18,ISOLATED(i)='1');
      assert as_nat(val)=EXPECTED(i) report "Four-band probe " & integer'image(i) &
          " expected " & integer'image(EXPECTED(i)) & " got " & integer'image(as_nat(val)) severity failure;
    end loop;
    -- Same center, median and raw D=6, with the stripe target differing
    -- by one blue code. The Chebyshev RGB distance advantage changes from
    -- six (23-17) to seven (23-16), exactly the rejection threshold.
    observed:=(target=>p(56,56,57),support=>3,span=>12,chroma=>0);
    val:=reconstruct_surface(p(40,40,40),p(79,79,79),observed,6,0,4,6,18,false);
    assert val=p(67,67,67) report "False cross-region veto" severity failure;
    observed.target:=p(56,56,56);
    val:=reconstruct_surface(p(40,40,40),p(79,79,79),observed,6,0,4,6,18,false);
    assert val=p(40,40,40) report "Missed cross-region veto" severity failure;
    observed.support:=2;
    val:=reconstruct_surface(p(40,40,40),p(79,79,79),observed,6,0,4,6,18,false);
    assert val=p(67,67,67) report "Unsupported veto" severity failure;
    observed.support:=3;
    observed.span:=11;
    val:=reconstruct_surface(p(40,40,40),p(79,79,79),observed,6,0,4,6,18,false);
    assert val=p(69,69,69) report "Low-span legacy merge changed" severity failure;
    val:=reconstruct_surface(p(40,40,40),p(79,79,79),observed,10,0,4,15,18,false);
    assert val=p(40,40,40) report "Low-span legacy protection changed" severity failure;
    report "FOUR BANDS PASS 20 independently calculated reconstruction cases, 5 explicit veto/span boundary cases and vertical/horizontal equal-luma and tie cases";
    finish;wait;
  end process;
end architecture;
