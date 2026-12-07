library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.pic2_types.all;
use work.jpeg_reader_pkg.all;

package bmp_writer_pkg is
  type bmp_file_t is file of character;
  procedure bmp_header(file dst : bmp_file_t; w,h : positive);
  procedure bmp_pixel(file dst : bmp_file_t; p : pixel_t);
  procedure bmp_end_line(file dst : bmp_file_t; w : positive);
  procedure write_frame(path : string; variable pixels : in frame_ptr; w,h : positive);
  procedure read_image(path, decoded_bmp : string; variable pixels : out frame_ptr;
                       variable w,h : out natural);
end package;

package body bmp_writer_pkg is
  procedure b(file dst : bmp_file_t; v : natural) is
  begin write(dst,character'val(v mod 256)); end;
  procedure le32(file dst : bmp_file_t; v : integer) is
    variable raw : signed(31 downto 0) := to_signed(v,32);
  begin
    for i in 0 to 3 loop b(dst,to_integer(unsigned(raw(8*i+7 downto 8*i)))); end loop;
  end;
  procedure bmp_header(file dst : bmp_file_t; w,h : positive) is
    constant bytes : positive := ((3*w+3)/4)*4*h;
  begin
    write(dst,'B'); write(dst,'M'); le32(dst,54+bytes); le32(dst,0); le32(dst,54);
    le32(dst,40); le32(dst,w); le32(dst,-h); -- top-down, first beat is top left
    b(dst,1); b(dst,0); b(dst,24); b(dst,0);
    le32(dst,0); le32(dst,bytes); le32(dst,0); le32(dst,0); le32(dst,0); le32(dst,0);
  end;
  procedure bmp_pixel(file dst : bmp_file_t; p : pixel_t) is
    variable c : rgb_t := unpack(p);
  begin b(dst,c(2)); b(dst,c(1)); b(dst,c(0)); end;
  procedure bmp_end_line(file dst : bmp_file_t; w : positive) is
  begin
    for i in 1 to ((4-((3*w) mod 4)) mod 4) loop b(dst,0); end loop;
  end;
  procedure write_frame(path : string; variable pixels : in frame_ptr; w,h : positive) is
    file dst : bmp_file_t open write_mode is path;
  begin
    bmp_header(dst,w,h);
    for y in 0 to h-1 loop
      for x in 0 to w-1 loop bmp_pixel(dst,pixels(y*w+x)); end loop;
      bmp_end_line(dst,w);
    end loop;
  end;
  procedure read_image(path, decoded_bmp : string; variable pixels : out frame_ptr;
                       variable w,h : out natural) is
    file src : bmp_file_t;
    variable ch : character;
    variable header : unsigned(431 downto 0);
    variable offset, dib_size, signed_height, row, blue, green, red : integer;
    impure function next_byte return natural is
      variable c : character;
    begin
      assert not endfile(src) report "Truncated input BMP: " & path severity failure;
      read(src,c);
      return character'pos(c);
    end;
  begin
    file_open(src,path,read_mode);
    read(src,ch);
    if ch /= 'B' then
      file_close(src);
      read_jpeg(path,pixels,w,h);
      if decoded_bmp /= "" then write_frame(decoded_bmp,pixels,w,h); end if;
      return;
    end if;
    header(7 downto 0) := x"42";
    for i in 1 to 53 loop
      header(i*8+7 downto i*8) := to_unsigned(next_byte,8);
    end loop;
    assert header(15 downto 8)=x"4D" and header(239 downto 208)=x"00180001"
      and header(271 downto 240)=0 report "Expected uncompressed 24-bit BMP" severity failure;
    offset := to_integer(header(111 downto 80));
    dib_size := to_integer(header(143 downto 112));
    assert dib_size>=40 and offset>=54 and offset-14>=dib_size
      report "Invalid BMP header or pixel offset" severity failure;
    w := to_integer(signed(header(175 downto 144)));
    signed_height := to_integer(signed(header(207 downto 176)));
    assert w>0 and w<=65535 and signed_height/=0 and abs(signed_height)<=65535
      report "Unsupported BMP dimensions" severity failure;
    h := abs(signed_height);
    assert w<=integer'high/h report "BMP frame too large" severity failure;
    for i in 55 to offset loop read(src,ch); end loop;
    pixels := new frame_t(0 to w*h-1);
    for y in 0 to h-1 loop
      if signed_height<0 then row:=y; else row:=h-1-y; end if;
      for x in 0 to w-1 loop
        blue:=next_byte;
        green:=next_byte;
        red:=next_byte;
        pixels(row*w+x):=red*65536+green*256+blue;
      end loop;
      for pad in 1 to w mod 4 loop blue:=next_byte; end loop;
    end loop;
    file_close(src);
  end;
end package body;

