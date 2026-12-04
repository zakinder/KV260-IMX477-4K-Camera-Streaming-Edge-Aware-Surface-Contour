// Reject isolated color-band changes using nine already-quantized colors.
// The median of each row, then the median of the three rows, is chosen by
// brightness. Selecting an existing color preserves a solid palette fill.
module matte_band_clean (
    input  wire         aclk,
    input  wire         advance,
    input  wire [599:0] taps,
    output reg  [23:0]  color
);
    function automatic [33:0] tag_color(input [23:0] rgb);
        reg [9:0] brightness;
        begin
            brightness = {2'b00,rgb[23:16]} + {1'b0,rgb[15:8],1'b0} + {2'b00,rgb[7:0]};
            tag_color = {brightness,rgb};
        end
    endfunction

    function automatic [33:0] middle(input [33:0] a, b, c);
        begin
            if (a[33:24] < b[33:24] && c[33:24] < b[33:24])
                middle = a[33:24] > c[33:24] ? a : c;
            else if (a[33:24] > b[33:24] && c[33:24] > b[33:24])
                middle = a[33:24] < c[33:24] ? a : c;
            else
                middle = b;
        end
    endfunction

    reg [33:0] patch [0:8];
    reg [33:0] row_mid [0:2];
    genvar y, x;
    generate for (y=0; y<3; y=y+1) begin : row
        for (x=0; x<3; x=x+1) begin : col
            always @(posedge aclk)
                if (advance)
                    patch[3*y+x] <= tag_color(taps[(10*y+2*x)*24 +: 24]);
        end
        always @(posedge aclk)
            if (advance)
                row_mid[y] <= middle(patch[3*y],patch[3*y+1],patch[3*y+2]);
    end endgenerate
    wire [33:0] selected = middle(row_mid[0],row_mid[1],row_mid[2]);
    always @(posedge aclk)
        if (advance)
            color <= selected[23:0];
endmodule
