--------------------------------------------------------------------------------
-- File        : painterly_matte_pkg.vhd
-- Description : Shared streaming pixel types, strict VHDL-93/2008 subtypes,
--               exact locked LUT arrays, Q3.10 CCM defaults, and arithmetic
--               helpers for the Edge-Preserving Muted-Matte Painterly Filter.
-- Parity      : 100% bit-exact with painterly_matte_model.py
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package painterly_matte_pkg is

  -- Named constrained subtypes for strict VHDL-93/2002/2008 subprogram safety
  subtype u6_t    is unsigned(5 downto 0);
  subtype u8_t    is unsigned(7 downto 0);
  subtype u9_t    is unsigned(8 downto 0);
  subtype slv24_t is std_logic_vector(23 downto 0);

  -- Streaming RGB video record matching KV260/IMX477 VFP iRgb / oRgb style
  type rgb_stream_t is record
    red   : u8_t;
    green : u8_t;
    blue  : u8_t;
    valid : std_logic;
    sof   : std_logic;
    eol   : std_logic;
    eof   : std_logic;
  end record;

  constant RGB_STREAM_IDLE : rgb_stream_t := (
    red   => (others => '0'),
    green => (others => '0'),
    blue  => (others => '0'),
    valid => '0',
    sof   => '0',
    eol   => '0',
    eof   => '0'
  );

  type rgb24_t is record
    r : u8_t;
    g : u8_t;
    b : u8_t;
  end record;

  constant RGB24_ZERO : rgb24_t := (
    r => (others => '0'),
    g => (others => '0'),
    b => (others => '0')
  );

  type rgb24_array_t is array (natural range <>) of rgb24_t;
  subtype rgb24_5_t  is rgb24_array_t(0 to 4);
  type u8_lut256_t   is array (0 to 255) of u8_t;
  type u9_lut256_t   is array (0 to 255) of u9_t;
  type u6_lut256_t   is array (0 to 255) of u6_t;
  type int_lut256_t  is array (0 to 255) of integer;
  type int_5x5_t     is array (0 to 24)  of integer;
  type ccm_3x3_t     is array (0 to 2, 0 to 2) of integer;
  type offset_3_t    is array (0 to 2) of integer;

  -- Stage 2 Locked IMX477 Radiometric Defaults (override via top generics)
  constant DEFAULT_B_OFF : offset_3_t := (24, 29, 22);
  constant DEFAULT_M_CCM : ccm_3x3_t  := (
    ( 2932, -393,   69),
    (  266, 1955,  394),
    (  -83, -214, 2601)
  );

  -- Neutral Pass-Through CCM Preset (for pre-graded sRGB streams)
  constant NEUTRAL_B_OFF : offset_3_t := (0, 0, 0);
  constant NEUTRAL_M_CCM : ccm_3x3_t  := (
    (1024,    0,    0),
    (   0, 1024,    0),
    (   0,    0, 1024)
  );

  -- Stage 3 Symmetric 5x5 Spatial Weights (row-major, sum = 84)
  constant WS_5X5_FLAT : int_5x5_t := (
    1, 2, 3, 2, 1,
    2, 5, 6, 5, 2,
    3, 6, 8, 6, 3,
    2, 5, 6, 5, 2,
    1, 2, 3, 2, 1
  );

  -- Stage 2 Exposure LUT: round(255 * (v/255)^0.702), 256x8u
  constant T_EXP_LUT_INT : int_lut256_t := (
      0,   5,   8,  11,  14,  16,  18,  20,  22,  24,  26,  28,  30,  32,  33,  35,
     37,  38,  40,  41,  43,  44,  46,  47,  49,  50,  51,  53,  54,  55,  57,  58,
     59,  61,  62,  63,  65,  66,  67,  68,  69,  71,  72,  73,  74,  75,  77,  78,
     79,  80,  81,  82,  84,  85,  86,  87,  88,  89,  90,  91,  92,  93,  94,  96,
     97,  98,  99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112,
    113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127, 128,
    128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 140, 141, 142,
    143, 144, 145, 146, 147, 148, 148, 149, 150, 151, 152, 153, 154, 155, 155, 156,
    157, 158, 159, 160, 161, 161, 162, 163, 164, 165, 166, 167, 167, 168, 169, 170,
    171, 172, 172, 173, 174, 175, 176, 177, 177, 178, 179, 180, 181, 181, 182, 183,
    184, 185, 185, 186, 187, 188, 189, 189, 190, 191, 192, 193, 193, 194, 195, 196,
    197, 197, 198, 199, 200, 200, 201, 202, 203, 204, 204, 205, 206, 207, 207, 208,
    209, 210, 210, 211, 212, 213, 214, 214, 215, 216, 217, 217, 218, 219, 220, 220,
    221, 222, 223, 223, 224, 225, 225, 226, 227, 228, 228, 229, 230, 231, 231, 232,
    233, 234, 234, 235, 236, 236, 237, 238, 239, 239, 240, 241, 242, 242, 243, 244,
    244, 245, 246, 247, 247, 248, 249, 249, 250, 251, 251, 252, 253, 254, 254, 255
  );

  -- Stage 4 Muted-Matte Luminance Curve: [0..255] -> [20..242], 256x8u
  constant T_MATTE_LUT_INT : int_lut256_t := (
     20,  21,  22,  22,  23,  24,  25,  26,  26,  27,  28,  29,  30,  30,  31,  32,
     33,  34,  34,  35,  36,  37,  38,  39,  39,  40,  41,  42,  43,  44,  44,  45,
     46,  47,  48,  49,  49,  50,  51,  52,  53,  54,  55,  55,  56,  57,  58,  59,
     60,  61,  61,  62,  63,  64,  65,  66,  67,  67,  68,  69,  70,  71,  72,  73,
     74,  75,  75,  76,  77,  78,  79,  80,  81,  82,  83,  83,  84,  85,  86,  87,
     88,  89,  90,  91,  91,  92,  93,  94,  95,  96,  97,  98,  99, 100, 100, 101,
    102, 103, 104, 105, 106, 107, 108, 109, 110, 110, 111, 112, 113, 114, 115, 116,
    117, 118, 119, 120, 120, 121, 122, 123, 124, 125, 126, 127, 128, 129, 130, 131,
    131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 142, 143, 144, 145,
    146, 147, 148, 149, 150, 151, 152, 152, 153, 154, 155, 156, 157, 158, 159, 160,
    161, 162, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 171, 172, 173, 174,
    175, 176, 177, 178, 179, 179, 180, 181, 182, 183, 184, 185, 186, 187, 187, 188,
    189, 190, 191, 192, 193, 194, 195, 195, 196, 197, 198, 199, 200, 201, 201, 202,
    203, 204, 205, 206, 207, 207, 208, 209, 210, 211, 212, 213, 213, 214, 215, 216,
    217, 218, 218, 219, 220, 221, 222, 223, 223, 224, 225, 226, 227, 228, 228, 229,
    230, 231, 232, 232, 233, 234, 235, 236, 236, 237, 238, 239, 240, 240, 241, 242
  );

  -- Stage 4 Luminance-Adaptive Chroma Scale (Q1.8, 256 = 1.00), 256x9u
  constant S_CHROMA_LUT_INT : int_lut256_t := (
    154, 154, 154, 154, 154, 154, 154, 154, 154, 154, 154, 154, 154, 154, 154, 154,
    154, 154, 154, 154, 154, 154, 154, 154, 154, 156, 158, 161, 163, 166, 168, 170,
    173, 175, 178, 180, 182, 185, 187, 190, 192, 194, 197, 199, 202, 204, 206, 209,
    211, 214, 216, 218, 221, 223, 226, 228, 230, 230, 230, 230, 230, 230, 230, 230,
    230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230,
    230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230,
    230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230,
    230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230,
    230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230,
    230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230,
    230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230,
    230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230,
    230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230, 230,
    230, 230, 230, 230, 230, 230, 230, 230, 230, 229, 228, 227, 227, 226, 225, 224,
    223, 223, 222, 221, 220, 220, 219, 218, 217, 217, 216, 215, 214, 214, 213, 212,
    211, 210, 210, 209, 208, 207, 207, 206, 205, 204, 204, 203, 202, 201, 200, 200
  );

  -- Stage 3 Pass 1 Range Kernel (sigma_r = 32.0, 256x6u)
  constant WR_LUT_PASS1_INT : int_lut256_t := (
     32,  32,  32,  32,  32,  32,  31,  31,  31,  31,  30,  30,  30,  29,  29,  29,
     28,  28,  27,  27,  26,  26,  25,  25,  24,  24,  23,  22,  22,  21,  21,  20,
     19,  19,  18,  18,  17,  16,  16,  15,  15,  14,  14,  13,  12,  12,  11,  11,
     10,  10,   9,   9,   9,   8,   8,   7,   7,   7,   6,   6,   6,   5,   5,   5,
      4,   4,   4,   4,   3,   3,   3,   3,   3,   2,   2,   2,   2,   2,   2,   2,
      1,   1,   1,   1,   1,   1,   1,   1,   1,   1,   1,   1,   1,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0
  );

  -- Stage 3 Pass 2 Range Kernel (sigma_r = 26.0, 256x6u)
  constant WR_LUT_PASS2_INT : int_lut256_t := (
     32,  32,  32,  32,  32,  31,  31,  31,  31,  30,  30,  29,  29,  28,  28,  27,
     26,  26,  25,  25,  24,  23,  22,  22,  21,  20,  19,  19,  18,  17,  16,  16,
     15,  14,  14,  13,  12,  12,  11,  10,  10,   9,   9,   8,   8,   7,   7,   6,
      6,   5,   5,   5,   4,   4,   4,   3,   3,   3,   3,   2,   2,   2,   2,   2,
      2,   1,   1,   1,   1,   1,   1,   1,   1,   1,   1,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0
  );

  -- Stage 3 Pass 3 Range Kernel (sigma_r = 22.0, 256x6u)
  constant WR_LUT_PASS3_INT : int_lut256_t := (
     32,  32,  32,  32,  31,  31,  31,  30,  30,  29,  29,  28,  28,  27,  26,  25,
     25,  24,  23,  22,  21,  20,  19,  19,  18,  17,  16,  15,  14,  13,  13,  12,
     11,  10,  10,   9,   8,   8,   7,   7,   6,   6,   5,   5,   4,   4,   4,   3,
      3,   3,   2,   2,   2,   2,   2,   1,   1,   1,   1,   1,   1,   1,   1,   1,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,
      0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0
  );

  -- Utility functions (strict VHDL-93 named type-mark parameters)
  function clog2(n : positive) return positive;
  function pack_rgb24(px : rgb24_t) return slv24_t;
  function unpack_rgb24(v : slv24_t) return rgb24_t;
  function clip8_signed(x : signed) return u8_t;
  function clip8_unsigned(x : unsigned) return u8_t;
  function abs_diff8(a, b : u8_t) return u8_t;
  function max3_u8(a, b, c : u8_t) return u8_t;
  function to_u8_lut(arr : int_lut256_t) return u8_lut256_t;
  function to_u9_lut(arr : int_lut256_t) return u9_lut256_t;
  function select_wr_lut(pass_id : integer) return u6_lut256_t;
  function mul_ws_const(ws : integer; wr : u6_t) return u9_t;

end package;

package body painterly_matte_pkg is

  function clog2(n : positive) return positive is
    variable v : integer := n - 1;
    variable r : integer := 0;
  begin
    if n <= 1 then
      return 1;
    end if;
    while v > 0 loop
      v := v / 2;
      r := r + 1;
    end loop;
    return r;
  end function;

  function pack_rgb24(px : rgb24_t) return slv24_t is
  begin
    return std_logic_vector(px.r) & std_logic_vector(px.g) & std_logic_vector(px.b);
  end function;

  function unpack_rgb24(v : slv24_t) return rgb24_t is
    variable res : rgb24_t;
  begin
    res.r := unsigned(v(23 downto 16));
    res.g := unsigned(v(15 downto 8));
    res.b := unsigned(v(7 downto 0));
    return res;
  end function;

  function clip8_signed(x : signed) return u8_t is
  begin
    if x < 0 then
      return to_unsigned(0, 8);
    elsif x > 255 then
      return to_unsigned(255, 8);
    else
      return resize(unsigned(x), 8);
    end if;
  end function;

  function clip8_unsigned(x : unsigned) return u8_t is
  begin
    if x > 255 then
      return to_unsigned(255, 8);
    else
      return resize(x, 8);
    end if;
  end function;

  function abs_diff8(a, b : u8_t) return u8_t is
  begin
    if a >= b then
      return a - b;
    else
      return b - a;
    end if;
  end function;

  function max3_u8(a, b, c : u8_t) return u8_t is
    variable m : u8_t;
  begin
    if a >= b then
      m := a;
    else
      m := b;
    end if;
    if c > m then
      return c;
    else
      return m;
    end if;
  end function;

  function to_u8_lut(arr : int_lut256_t) return u8_lut256_t is
    variable res : u8_lut256_t;
  begin
    for i in 0 to 255 loop
      res(i) := to_unsigned(arr(i), 8);
    end loop;
    return res;
  end function;

  function to_u9_lut(arr : int_lut256_t) return u9_lut256_t is
    variable res : u9_lut256_t;
  begin
    for i in 0 to 255 loop
      res(i) := to_unsigned(arr(i), 9);
    end loop;
    return res;
  end function;

  function select_wr_lut(pass_id : integer) return u6_lut256_t is
    variable res : u6_lut256_t;
  begin
    for i in 0 to 255 loop
      if pass_id = 1 then
        res(i) := to_unsigned(WR_LUT_PASS1_INT(i), 6);
      elsif pass_id = 2 then
        res(i) := to_unsigned(WR_LUT_PASS2_INT(i), 6);
      else
        res(i) := to_unsigned(WR_LUT_PASS3_INT(i), 6);
      end if;
    end loop;
    return res;
  end function;

  -- DSP-free exact shift-add multiply for Ws in {1, 2, 3, 5, 6, 8}
  function mul_ws_const(ws : integer; wr : u6_t) return u9_t is
    variable w9 : u9_t := resize(wr, 9);
  begin
    case ws is
      when 1      => return w9;
      when 2      => return shift_left(w9, 1);
      when 3      => return w9 + shift_left(w9, 1);
      when 5      => return w9 + shift_left(w9, 2);
      when 6      => return shift_left(w9, 1) + shift_left(w9, 2);
      when 8      => return shift_left(w9, 3);
      when others => return (others => '0');
    end case;
  end function;

end package body;