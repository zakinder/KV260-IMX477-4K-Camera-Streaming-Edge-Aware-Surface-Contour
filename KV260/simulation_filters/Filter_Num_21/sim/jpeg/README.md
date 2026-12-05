# Reproduce the decoded input from PIC1.jpg

The upstream testbench decodes a baseline JPEG into an RGB raster before driving the camera stream. The following commands use the same VHDL decoder. From the project root, run them in Bash or Git Bash with GHDL on PATH.

```bash
mkdir -p build/jpeg
cd build/jpeg
ghdl -a --std=08 ../../rtl/base/pic2_types.vhd ../../sim/jpeg/jpeg_reader_pkg.vhd ../../sim/jpeg/bmp_writer_pkg.vhd ../../sim/jpeg/tb_decode_jpeg.vhd
ghdl -e --std=08 tb_decode_jpeg
ghdl -r --std=08 tb_decode_jpeg -gG_INPUT=../../images/PIC1.jpg -gG_OUTPUT=PIC1_from_jpeg.bmp
cmp PIC1_from_jpeg.bmp ../../images/PIC1_decoded_3.bmp
```

On the packaged 2048 × 1152 PIC1 fixture, the generated BMP and the supplied decoder capture have SHA-256 `1c340617163b85cb1bed92071abaa080ad0e9ac1315ebb9f7ba8b9cf86a8f9e3`. The JPEG reader and BMP writer are simulation utilities. The hardware accepts decoded RGB on its stream interface.
