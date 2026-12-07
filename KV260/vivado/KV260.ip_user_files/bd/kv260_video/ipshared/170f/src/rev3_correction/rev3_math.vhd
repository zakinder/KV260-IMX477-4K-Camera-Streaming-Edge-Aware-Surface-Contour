-- Integer helpers for the VHDL-93 VFP IP file sets.
package rev3_math is
  function min_int(a, b : integer) return integer;
  function max_int(a, b : integer) return integer;
end package;
package body rev3_math is
  function min_int(a, b : integer) return integer is
  begin if a < b then return a; else return b; end if; end;
  function max_int(a, b : integer) return integer is
  begin if a > b then return a; else return b; end if; end;
end package body;
