library std;
use std.env.all;
use work.jpeg_reader_pkg.all;
use work.bmp_writer_pkg.all;

entity tb_decode_jpeg is
  generic (
    G_INPUT  : string;
    G_OUTPUT : string
  );
end entity;

architecture sim of tb_decode_jpeg is
begin
  process
    variable pixels : frame_ptr;
    variable width, height : natural;
  begin
    read_jpeg(G_INPUT, pixels, width, height);
    write_frame(G_OUTPUT, pixels, width, height);
    report "Decoded " & integer'image(width) & " x " & integer'image(height);
    finish;
    wait;
  end process;
end architecture;
