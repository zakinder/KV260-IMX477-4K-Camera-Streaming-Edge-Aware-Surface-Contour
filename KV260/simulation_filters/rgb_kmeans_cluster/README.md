# rgb_kmeans_cluster

From Windows CMD with Questa on PATH, run `run.cmd` for PIC1 or `run_img1_img12.cmd` for all twelve included JPEGs. To choose an image and a LUT, run `run.cmd images\PIC4.JPG config\centroids.txt`. Outputs go to results/PICn_filtered.bmp.

The sim/run_questa.do script determines frame dimensions from the baseline JPEG and compiles sim/sources.txt in order. tb/jpeg_reader_pkg.vhd and tb/bmp_writer_pkg.vhd provide the Filter_Num_1 image I/O. tb/tb_image.vhd configures the DUT, streams RGB10 pixels and checks output data for unknowns, SOF, EOL, EOF and frame completion. rtl/ contains the supplied clustering implementation and the shared pic2_types package used by the reference JPEG reader.

Each line of config/centroids.txt contains decimal centroid_lut_select, decimal k_ind_w and a six-digit hexadecimal centroid_lut_in word. Use one row per command without headers or comments. The example programs all 31 bank-4 entries in mode 15. The three bytes represent max, mid and min. Each row is held for two rising edges. The final mode remains active during the image, and write index 255 parks the port.

For GHDL, run `python sim/run_ghdl.py images/PIC4.JPG --lut config/centroids.txt`. The default Windows and GHDL flows send continuous pixels. The optional GHDL --gaps switch exercises source-valid interruptions. The DUT has no sink-ready input. A 64x36 PIC4 trial showed that source gaps can change output colors even when frame marker checks pass.
