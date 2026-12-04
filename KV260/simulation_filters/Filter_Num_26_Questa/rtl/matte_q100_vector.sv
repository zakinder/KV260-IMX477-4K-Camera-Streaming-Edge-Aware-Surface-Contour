// One accurate integer JPEG 1-D butterfly, reused for each row, column and
// component of an 8x8 tile. The inverse uses the transpose of the forward
// transform. The odd part and its transpose share the same factorization.
module matte_q100_vector (
    input  wire [127:0] samples,
    input  wire [1:0] pass,
    output wire [127:0] transformed
);
    wire inverse = pass[1];
    wire signed [31:0] x [0:7], result [0:7];
    for (genvar i=0; i<8; i=i+1) begin : lane
        assign x[i] = 32'($signed(samples[16*i +: 16]));
    end

    wire signed [31:0] s0 = x[0]+x[7], s1 = x[1]+x[6];
    wire signed [31:0] s2 = x[2]+x[5], s3 = x[3]+x[4];
    wire signed [31:0] v = inverse ? x[2] : s0-s3;
    wire signed [31:0] u = inverse ? x[6] : s1-s2;
    wire signed [31:0] base = 4433*(u+v);
    wire signed [31:0] even_a = base+6270*v, even_b = base-15137*u;

    wire signed [31:0] a = inverse ? x[7] : x[3]-x[4];
    wire signed [31:0] c = inverse ? x[5] : x[2]-x[5];
    wire signed [31:0] e = inverse ? x[3] : x[1]-x[6];
    wire signed [31:0] g = inverse ? x[1] : x[0]-x[7];
    wire signed [31:0] ae = a+e, cg = c+g;
    wire signed [31:0] j = 9633*(ae+cg);
    wire signed [31:0] p = -7373*(a+g), q = -20995*(c+e);
    wire signed [31:0] r = j-16069*ae, t = j-3196*cg;
    wire signed [31:0] odd_a = 2446*a+p+r, odd_c = 16819*c+q+t;
    wire signed [31:0] odd_e = 25172*e+q+r, odd_g = 12299*g+p+t;
    wire signed [31:0] e0 = (x[0]+x[4]) <<< 13;
    wire signed [31:0] e1 = (x[0]-x[4]) <<< 13;
    wire signed [31:0] i0 = e0+even_a, i1 = e1+even_b;
    wire signed [31:0] i2 = e1-even_b, i3 = e0-even_a;
    assign result[0] = inverse ? i0+odd_g : (s0+s1+s2+s3) <<< 13;
    assign result[1] = inverse ? i1+odd_e : odd_g;
    assign result[2] = inverse ? i2+odd_c : even_a;
    assign result[3] = inverse ? i3+odd_a : odd_e;
    assign result[4] = inverse ? i3-odd_a : (s0-s1-s2+s3) <<< 13;
    assign result[5] = inverse ? i2-odd_c : odd_c;
    assign result[6] = inverse ? i1-odd_e : even_b;
    assign result[7] = inverse ? i0-odd_g : odd_a;

    for (genvar i=0; i<8; i=i+1) begin : descale
        wire signed [31:0] a11 = (result[i]+1024) >>> 11;
        wire signed [31:0] a15 = (result[i]+16384) >>> 15;
        wire signed [31:0] a18 = (result[i]+131072) >>> 18;
        // Unit JPEG quantizer. FDCT coefficients carry three fractional bits.
        wire signed [31:0] quant = a15 >= 0 ? (a15+4) >>> 3 : -((-a15+4) >>> 3);
        wire signed [15:0] clipped = a18 < -128 ? -16'sd128 :
                                     a18 > 127 ? 16'sd127 : a18[15:0];
        assign transformed[16*i +: 16] = pass == 1 ? quant[15:0] :
                                         pass == 3 ? clipped : a11[15:0];
    end
endmodule
