# Open Logic handshaked register slice

These two unmodified VHDL files break the final AXI4-Stream READY path and hold the RGB pixel, SOF and EOL together under downstream backpressure. The top instantiates a single stage with the ready interface enabled. The attribute package is required to analyze the source file. Both files compile in the same VHDL library.

Source repository [open-logic/open-logic](https://github.com/open-logic/open-logic/tree/5136eedce163fb23fecb647d7a00fc6861e4d6d0/src/base/vhdl) at commit `5136eedce163fb23fecb647d7a00fc6861e4d6d0`. The upstream licensing texts are included alongside the source. No upstream edits were made.

| Upstream path | Git blob SHA-1 |
| --- | --- |
| src/base/vhdl/olo_base_pkg_attribute.vhd | 08b0f417bb1a02353db4b3de0af46fe5df9709c3 |
| src/base/vhdl/olo_base_pl_stage.vhd | c07f336e29863a108d834d80001bedab2741fefd |
| License.txt | c253d16ede84dbab797f25ca44618945518853b0 |
| LGPL2_1.txt | 16661771c7704aab4bf7bfce6a3707bbfc33b258 |
