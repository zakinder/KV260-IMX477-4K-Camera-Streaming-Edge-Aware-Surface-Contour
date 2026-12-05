// RGB10 AXI4-Stream in and out. Each accepted SOF selects the frame's grade.
// 0 = general portrait; 1 = geometric color chart; 2 = low-key matte portrait.
// The low two input bits per channel are discarded by the RGB8 grading stage.
module axis_vector_matte #(
    parameter integer FRAME_WIDTH  = 2048,
    parameter integer FRAME_HEIGHT = 1152,
    parameter bit MATCH_PREVIEW_RGB = 1'b1,
    parameter bit JPEG_BLOCKS = 1'b1,
    parameter bit TEXTURE_AWARE = 1'b0,
    parameter bit PORTRAIT_RECONSTRUCT = 1'b1
) (
    input  wire        aclk,
    input  wire        aresetn,
    input  wire [1:0]  profile,
    input  wire [31:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,
    input  wire        s_axis_tuser,
    input  wire        s_axis_tlast,
    output wire  [31:0] m_axis_tdata,
    output wire         m_axis_tvalid,
    input  wire        m_axis_tready,
    output wire         m_axis_tuser,
    output wire         m_axis_tlast
);
    wire [599:0] taps, spatial_taps;
    wire [1:0] window_profile;
    wire window_valid, window_user, window_last;
    wire middle_ready;
    reg middle_valid, middle_user, middle_last;
    reg [1:0] middle_profile;
    reg [23:0] middle_chart_rgb;
    wire advance = !middle_valid || middle_ready;

    wire [31:0] denoised;
    wire [1:0] denoised_profile;
    wire denoised_valid, denoised_ready, denoised_user, denoised_last;
    matte_denoise #(.FRAME_WIDTH(FRAME_WIDTH)) denoise (
        .aclk(aclk), .aresetn(aresetn), .profile(profile),
        .s_axis_tdata(s_axis_tdata), .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready), .s_axis_tuser(s_axis_tuser), .s_axis_tlast(s_axis_tlast),
        .m_axis_tdata(denoised), .m_axis_tvalid(denoised_valid), .m_axis_tready(denoised_ready),
        .m_axis_tuser(denoised_user), .m_axis_tlast(denoised_last), .m_profile(denoised_profile)
    );

    matte_window5 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT),
                    .CONTEXT_SPACING(8)) window (
        .aclk(aclk), .aresetn(aresetn), .profile(denoised_profile),
        .s_axis_tdata(denoised), .s_axis_tvalid(denoised_valid),
        .s_axis_tready(denoised_ready), .s_axis_tuser(denoised_user),
        .s_axis_tlast(denoised_last), .m_taps(taps), .m_context_taps(spatial_taps),
        .m_valid(window_valid), .m_ready(advance), .m_profile(window_profile),
        .m_user(window_user), .m_last(window_last)
    );

    // Five 11-bit row sums per component. Keep arithmetic unsigned throughout.
    reg [10:0] row_sum [0:2][0:4];
    reg [12:0] total [0:2];
    reg [23:0] mean_rgb;
    genvar c, r;
    generate
        for (c = 0; c < 3; c = c+1) begin : component
            for (r = 0; r < 5; r = r+1) begin : row
                wire [7:0] p [0:4];
                for (genvar x = 0; x < 5; x = x+1) begin : col
                    assign p[x] = taps[(5*r+x)*24 + 8*c +: 8];
                end
                always @(posedge aclk)
                    if (advance)
                        row_sum[c][r] <= {3'b0,p[0]} + {3'b0,p[1]} +
                                         {3'b0,p[2]} + {3'b0,p[3]} + {3'b0,p[4]};
            end
            always @(posedge aclk)
                if (advance)
                    total[c] <= {2'b0,row_sum[c][0]} + {2'b0,row_sum[c][1]} +
                                {2'b0,row_sum[c][2]} + {2'b0,row_sum[c][3]} +
                                {2'b0,row_sum[c][4]};

            // Exact floor((sum+12)/25) over sum=0..6375. 25*5243=2^17+3.
            wire [12:0] rounded_sum = total[c] + 13'd12;
            wire [25:0] product = rounded_sum * 13'd5243;
            always @(posedge aclk)
                if (advance)
                    mean_rgb[8*c +: 8] <= product[24:17];
        end
    endgenerate

    reg [6:0] valid_pipe, sof_pipe, eol_pipe;
    reg [1:0] profile_pipe [0:6];
    wire [23:0] chart_color, portrait_color, broad_rgb;
    reg [23:0] broad_pipe [0:3], chart_pipe [0:3];
    wire [23:0] spatial_mean, guided_rgb;
    wire [7:0] span_luma;
    wire signed [12:0] horizontal_delta, vertical_delta;
    matte_spatial_context spatial_context (
        .aclk(aclk), .advance(advance), .taps(spatial_taps), .fine_rgb(mean_rgb),
        .mean_rgb(spatial_mean), .guided_rgb(guided_rgb), .span_luma(span_luma),
        .horizontal_delta(horizontal_delta), .vertical_delta(vertical_delta)
    );
    matte_chart_pregrade chart_base (.aclk(aclk), .advance(advance), .taps(taps),
                                    .rgb(chart_color));
    matte_context #(.FRAME_WIDTH(FRAME_WIDTH)) broad_context (
        .aclk(aclk), .aresetn(aresetn), .advance(advance),
        .valid(valid_pipe[2]), .sof(sof_pipe[2]), .eol(eol_pipe[2]),
        .rgb(mean_rgb), .broad_rgb(broad_rgb)
    );
    // Track scene exposure from accepted dense RGB means. The bounds are
    // registered in parallel with the existing broad-color pipeline.
    wire [23:0] shadow_rgb, highlight_rgb;
    reg [23:0] shadow_pipe [0:3], highlight_pipe [0:3];
    matte_scene_exposure #(.FRAME_WIDTH(FRAME_WIDTH)) scene_exposure (
        .aclk(aclk), .aresetn(aresetn), .advance(advance), .valid(valid_pipe[2]),
        .sof(sof_pipe[2]), .eol(eol_pipe[2]), .rgb(mean_rgb),
        .shadow_rgb(shadow_rgb), .highlight_rgb(highlight_rgb)
    );
    // The spatial descriptors take four more enabled edges after the dense
    // RGB mean. Delay the causal context and chart path by the same amount.
    integer j;
    always @(posedge aclk)
        if (advance) begin
            broad_pipe[0] <= broad_rgb;
            shadow_pipe[0] <= shadow_rgb;
            highlight_pipe[0] <= highlight_rgb;
            chart_pipe[0] <= chart_color;
            for (j=1; j<4; j=j+1) begin
                broad_pipe[j] <= broad_pipe[j-1];
                shadow_pipe[j] <= shadow_pipe[j-1];
                highlight_pipe[j] <= highlight_pipe[j-1];
                chart_pipe[j] <= chart_pipe[j-1];
            end
        end
    matte_portrait portrait (
        .aclk(aclk), .advance(advance), .rgb(guided_rgb), .broad_rgb(broad_pipe[3]),
        .mean_rgb(spatial_mean), .span_luma(span_luma),
        .shadow_rgb(shadow_pipe[3]), .highlight_rgb(highlight_pipe[3]),
        .horizontal_delta(horizontal_delta), .vertical_delta(vertical_delta),
        .low_key(profile_pipe[6] == 2'd2), .color(portrait_color)
    );

    // Carry the frame sidebands and chart pregrade through the portrait decision ROM pipeline.
    localparam integer REFINEMENT_ALIGN = 4;
    reg refine_valid_q [0:REFINEMENT_ALIGN-1];
    reg refine_user_q [0:REFINEMENT_ALIGN-1];
    reg refine_last_q [0:REFINEMENT_ALIGN-1];
    reg [1:0] refine_profile_q [0:REFINEMENT_ALIGN-1];
    reg [23:0] refine_chart_q [0:REFINEMENT_ALIGN-1];
    integer a;
    always @(posedge aclk) begin
        if (!aresetn) begin
            for (a=0; a<REFINEMENT_ALIGN; a=a+1) refine_valid_q[a] <= 1'b0;
        end else if (advance) begin
            refine_valid_q[0] <= valid_pipe[6];
            refine_user_q[0] <= sof_pipe[6];
            refine_last_q[0] <= eol_pipe[6];
            refine_profile_q[0] <= profile_pipe[6];
            refine_chart_q[0] <= chart_pipe[3];
            for (a=1; a<REFINEMENT_ALIGN; a=a+1) begin
                refine_valid_q[a] <= refine_valid_q[a-1];
                refine_user_q[a] <= refine_user_q[a-1];
                refine_last_q[a] <= refine_last_q[a-1];
                refine_profile_q[a] <= refine_profile_q[a-1];
                refine_chart_q[a] <= refine_chart_q[a-1];
            end
        end
    end

    // One clock enable holds all data and frame metadata under backpressure.
    // Payload registers need no reset. The valid bits reject their old contents.
    integer k;
    always @(posedge aclk) begin
        if (!aresetn) begin
            valid_pipe    <= 0;
            middle_valid <= 0;
            middle_user  <= 0;
            middle_last  <= 0;
        end else if (advance) begin
            valid_pipe <= {valid_pipe[5:0],window_valid};
            sof_pipe   <= {sof_pipe[5:0],window_user};
            eol_pipe   <= {eol_pipe[5:0],window_last};
            profile_pipe[0] <= window_profile;
            for (k = 1; k < 7; k = k+1) begin
                profile_pipe[k] <= profile_pipe[k-1];
            end
            middle_valid   <= refine_valid_q[REFINEMENT_ALIGN-1];
            middle_user    <= refine_user_q[REFINEMENT_ALIGN-1];
            middle_last    <= refine_last_q[REFINEMENT_ALIGN-1];
            middle_profile <= refine_profile_q[REFINEMENT_ALIGN-1];
            middle_chart_rgb <= refine_chart_q[REFINEMENT_ALIGN-1];
        end
    end
    wire second_valid, second_ready, second_user, second_last;
    wire [1:0] second_profile;
    wire [23:0] second_rgb;
    generate
        if (JPEG_BLOCKS) begin : chart_intermediate_jpeg
            matte_jpeg_q100 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT)) codec (
                .aclk(aclk), .aresetn(aresetn),
                .s_rgb(middle_profile == 2'd1 ? middle_chart_rgb : portrait_color),
                .s_profile(middle_profile), .s_valid(middle_valid), .s_ready(middle_ready),
                .s_user(middle_user), .s_last(middle_last),
                .m_rgb(second_rgb), .m_profile(second_profile), .m_valid(second_valid),
                .m_ready(second_ready), .m_user(second_user), .m_last(second_last)
            );
        end else begin : chart_intermediate_color
            reg [3:0] bridge_valid, bridge_user, bridge_last;
            reg [1:0] bridge_profile [0:3];
            reg [23:0] bridge_rgb [0:3];
            wire bridge_advance = !bridge_valid[3] || second_ready;
            assign middle_ready = bridge_advance;
            wire [23:0] converted;
            matte_jpeg_color color_roundtrip (.aclk(aclk), .advance(bridge_advance),
                                             .rgb(middle_chart_rgb), .color(converted));
            integer b;
            always @(posedge aclk) begin
                if (!aresetn)
                    bridge_valid <= 0;
                else if (bridge_advance) begin
                    bridge_valid <= {bridge_valid[2:0],middle_valid};
                    bridge_user <= {bridge_user[2:0],middle_user};
                    bridge_last <= {bridge_last[2:0],middle_last};
                    bridge_profile[0] <= middle_profile;
                    // The classifier's registered subtree outputs belong to middle_valid.
                    // The bridge captures its decoded color when it consumes that slot.
                    bridge_rgb[0] <= portrait_color;
                    for (b=1; b<4; b=b+1) begin
                        bridge_profile[b] <= bridge_profile[b-1];
                        bridge_rgb[b] <= bridge_rgb[b-1];
                    end
                end
            end
            assign second_valid = bridge_valid[3];
            assign second_user = bridge_user[3];
            assign second_last = bridge_last[3];
            assign second_profile = bridge_profile[3];
            assign second_rgb = bridge_profile[3] == 2'd1 ? converted : bridge_rgb[3];
        end
    endgenerate
    wire [31:0] second_data = {2'b0,second_rgb[23:16],2'b0,second_rgb[15:8],2'b0,second_rgb[7:0],2'b0};

    // The second window sees completed portrait bands or pregraded chart RGB.
    // Its backpressure is independent of the first-window arithmetic pipeline.
    wire [599:0] finish_taps, band_taps;
    wire [1:0] finish_profile;
    wire finish_valid, finish_user, finish_last;
    reg raw_valid, raw_user, raw_last, raw_chart;
    reg [23:0] raw_rgb;
    wire raw_ready;
    wire finish_advance = !raw_valid || raw_ready;
    matte_window5 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT),
                    .TAP_SPACING(2), .CONTEXT_SPACING(2)) finish_window (
        .aclk(aclk), .aresetn(aresetn), .profile(second_profile),
        .s_axis_tdata(second_data), .s_axis_tvalid(second_valid),
        .s_axis_tready(second_ready), .s_axis_tuser(second_user), .s_axis_tlast(second_last),
        .m_taps(finish_taps), .m_context_taps(band_taps), .m_valid(finish_valid), .m_ready(finish_advance),
        .m_profile(finish_profile), .m_user(finish_user), .m_last(finish_last)
    );

    wire [23:0] normalized, chart_final, clean_band;
    matte_range_filter chart_smooth (.aclk(aclk), .advance(finish_advance),
                                     .taps(finish_taps), .rgb(normalized));
    matte_chart #(.MATCH_PREVIEW_RGB(MATCH_PREVIEW_RGB && !JPEG_BLOCKS),
                  .NEUTRAL_ENDPOINTS(!JPEG_BLOCKS)) chart_grade (.aclk(aclk), .advance(finish_advance),
                             .rgb(normalized), .color(chart_final));
    matte_band_clean #(.TEXTURE_AWARE(TEXTURE_AWARE)) portrait_finish (.aclk(aclk), .advance(finish_advance),
                                      .taps(band_taps), .color(clean_band));

    // Chart smoothing and quantization consume five plus three enabled clocks.
    // Delay the seven-stage portrait median by one clock for alignment.
    reg [23:0] band_delay;
    reg [7:0] end_valid, end_user, end_last, end_chart;
    wire [23:0] result = end_chart[7] ? chart_final : band_delay;
    always @(posedge aclk) begin
        if (!aresetn) begin
            end_valid <= 0;
            raw_valid <= 0;
            raw_user <= 0;
            raw_last <= 0;
        end else if (finish_advance) begin
            end_valid <= {end_valid[6:0],finish_valid};
            end_user  <= {end_user[6:0],finish_user};
            end_last  <= {end_last[6:0],finish_last};
            end_chart <= {end_chart[6:0],(finish_profile == 2'd1)};
            band_delay <= clean_band;
            raw_valid <= end_valid[7];
            raw_user  <= end_user[7];
            raw_last  <= end_last[7];
            raw_rgb <= result;
            raw_chart <= end_chart[7];
        end
    end
    wire [23:0] clean_rgb, output_rgb;
    wire clean_ready, clean_valid, clean_chart, clean_user, clean_last;
    wire [23:0] raw_guide;
    generate
        if (JPEG_BLOCKS) begin : chart_guide
            // The decoded A3 center guide arrives before normalization and
            // quantization. Delay it to the registered native palette output.
            reg [23:0] guide_pipe [0:7];
            reg [23:0] aligned_guide;
            assign raw_guide = aligned_guide;
            integer i;
            always @(posedge aclk) if (finish_advance) begin
                guide_pipe[0] <= finish_taps[24*12 +: 24];
                for (i=1; i<8; i=i+1)
                    guide_pipe[i] <= guide_pipe[i-1];
                aligned_guide <= guide_pipe[7];
            end
        end else begin : fast_guide
            assign raw_guide = 24'b0;
        end
    endgenerate
    matte_chart_clean #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT),
                      .CHART_VOTING(JPEG_BLOCKS != 0)) cleanup (
        .aclk(aclk), .aresetn(aresetn), .s_rgb(raw_rgb), .s_guide(raw_guide), .s_chart(raw_chart),
        .s_valid(raw_valid), .s_ready(raw_ready), .s_user(raw_user), .s_last(raw_last),
        .m_rgb(clean_rgb), .m_chart(clean_chart), .m_valid(clean_valid),
        .m_ready(clean_ready), .m_user(clean_user), .m_last(clean_last)
    );
    wire [23:0] graded_rgb;
    wire graded_valid, graded_ready, graded_user, graded_last, graded_chart;
    if (PORTRAIT_RECONSTRUCT) begin : reconstruct
        wire [599:0] neighbors;
        wire window_v, window_u, window_l;
        wire [1:0] kind;
        reg [4:0] v, u, l, chart;
        reg [23:0] center [0:4];
        wire step = !v[4] || graded_ready;
        wire [31:0] packed_rgb = {2'b0,clean_rgb[23:16],2'b0,clean_rgb[15:8],2'b0,clean_rgb[7:0],2'b0};
        matte_window5 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT)) neighborhood (
            .aclk(aclk), .aresetn(aresetn), .profile({1'b0,clean_chart}),
            .s_axis_tdata(packed_rgb), .s_axis_tvalid(clean_valid), .s_axis_tready(clean_ready),
            .s_axis_tuser(clean_user), .s_axis_tlast(clean_last), .m_taps(neighbors),
            .m_valid(window_v), .m_ready(step), .m_profile(kind), .m_user(window_u),
            .m_last(window_l), .m_context_taps()
        );
        wire [23:0] portrait_rgb;
        matte_portrait_vote #(.RECONSTRUCT(1)) spatial_vote (
            .aclk(aclk), .advance(step), .taps(neighbors), .color(portrait_rgb)
        );
        always @(posedge aclk) begin
            if (!aresetn) v <= 0;
            else if (step) begin
                v <= {v[3:0],window_v};
                u <= {u[3:0],window_u};
                l <= {l[3:0],window_l};
                chart <= {chart[3:0],kind[0]};
                center[0] <= neighbors[24*12 +: 24];
                for (int i=1; i<5; i++) center[i] <= center[i-1];
            end
        end
        assign graded_rgb = chart[4] ? center[4] : portrait_rgb;
        assign {graded_valid,graded_user,graded_last,graded_chart} = {v[4],u[4],l[4],chart[4]};
    end else begin : no_reconstruction
        assign {graded_rgb,graded_valid,graded_user,graded_last,graded_chart}
             = {clean_rgb,clean_valid,clean_user,clean_last,clean_chart};
        assign clean_ready = graded_ready;
    end
    generate
        if (JPEG_BLOCKS && MATCH_PREVIEW_RGB) begin : chart_final_jpeg
            matte_jpeg_q100 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT)) codec (
                .aclk(aclk), .aresetn(aresetn), .s_rgb(graded_rgb),
                .s_profile({1'b0,graded_chart}), .s_valid(graded_valid), .s_ready(graded_ready),
                .s_user(graded_user), .s_last(graded_last), .m_rgb(output_rgb), .m_profile(),
                .m_valid(m_axis_tvalid), .m_ready(m_axis_tready),
                .m_user(m_axis_tuser), .m_last(m_axis_tlast)
            );
        end else begin : native_or_fast_output
            assign graded_ready = m_axis_tready;
            assign output_rgb = graded_rgb;
            assign m_axis_tvalid = graded_valid;
            assign m_axis_tuser = graded_user;
            assign m_axis_tlast = graded_last;
        end
    endgenerate
    assign m_axis_tdata = {2'b0,output_rgb[23:16],2'b0,output_rgb[15:8],2'b0,output_rgb[7:0],2'b0};
endmodule
