// Preserve broad, flat color bands. In the dense 5x5 native-palette window,
// count only taps whose decoded A3 guide lies within 20 levels of the center.
module matte_chart_clean #(
    parameter integer FRAME_WIDTH = 2048,
    parameter integer FRAME_HEIGHT = 1152,
    parameter bit CHART_VOTING = 1,
    parameter bit RUNTIME_SIZE = 0
) (
    input  wire aclk, aresetn,
    input  wire [23:0] s_rgb, s_guide,
    input  wire s_chart, s_valid, s_user, s_last,
    output wire s_ready,
    output wire [23:0] m_rgb,
    output wire m_chart, m_valid, m_user, m_last,
    input  wire m_ready,
    input wire [15:0] active_width, active_height
);
    wire [599:0] taps;
    wire [1:0] profile;
    wire window_valid, window_user, window_last;
    reg [4:0] valid_pipe, chart_pipe, sof_pipe, eol_pipe;
    wire advance = !valid_pipe[4] || m_ready;
    wire [31:0] data = {2'b0,s_rgb[23:16],2'b0,s_rgb[15:8],2'b0,s_rgb[7:0],2'b0};
    matte_window5 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT), .RUNTIME_SIZE(RUNTIME_SIZE)) window (
        .active_width(active_width), .active_height(active_height),
        .aclk(aclk), .aresetn(aresetn), .profile({1'b0,s_chart}),
        .s_axis_tdata(data), .s_axis_tvalid(s_valid), .s_axis_tready(s_ready),
        .s_axis_tuser(s_user), .s_axis_tlast(s_last), .m_taps(taps), .m_context_taps(),
        .m_valid(window_valid), .m_ready(advance), .m_profile(profile),
        .m_user(window_user), .m_last(window_last)
    );

    wire [23:0] chart_color;
    if (CHART_VOTING) begin : chart_vote
        // Data and guide windows have identical geometry and run under the same
        // VALID, READY, reset and clock enable. Their pixel indices stay aligned.
        wire [599:0] guides;
        wire [31:0] guide_data = {2'b0,s_guide[23:16],2'b0,s_guide[15:8],
                                  2'b0,s_guide[7:0],2'b0};
        matte_window5 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT), .RUNTIME_SIZE(RUNTIME_SIZE)) guide_window (
            .active_width(active_width), .active_height(active_height),
        .aclk(aclk), .aresetn(aresetn), .profile({1'b0,s_chart}),
            .s_axis_tdata(guide_data), .s_axis_tvalid(s_valid), .s_axis_tready(),
            .s_axis_tuser(s_user), .s_axis_tlast(s_last), .m_taps(guides), .m_context_taps(),
            .m_valid(), .m_ready(advance), .m_profile(), .m_user(), .m_last()
        );
        wire [7:0] minimum [0:2], maximum [0:2];
        for (genvar c=0; c<3; c=c+1) begin : bounds
            wire [7:0] center = guides[24*12 + 8*c +: 8];
            assign minimum[c] = center<20 ? 8'd0 : center-8'd20;
            assign maximum[c] = center>235 ? 8'd255 : center+8'd20;
        end
        reg [599:0] taps0;
        reg [24:0] keep0, keep1, keep2;
        for (genvar i=0; i<25; i=i+1) begin : gate
            wire [2:0] close_channel;
            for (genvar c=0; c<3; c=c+1) begin : channel
                wire [7:0] value = guides[24*i + 8*c +: 8];
                assign close_channel[c] = value>=minimum[c] && value<=maximum[c];
            end
            always @(posedge aclk) if (advance) keep0[i] <= &close_channel;
        end
        always @(posedge aclk) if (advance) begin
            taps0 <= taps;
            keep1 <= keep0;
            keep2 <= keep1;
        end

        // Cancel unequal RGB votes in pairs. A strict majority always survives
        // cancellation; its true count is verified against all 25 original taps.
        function automatic [28:0] merge_votes(input [28:0] a,b);
            reg [4:0] na, nb;
            begin
                na = a[28:24];
                nb = b[28:24];
                if (a[23:0]==b[23:0]) merge_votes = {na+nb, a[23:0]};
                else if (na>=nb) merge_votes = {na-nb, a[23:0]};
                else merge_votes = {nb-na, b[23:0]};
            end
        endfunction
        for (genvar level=0; level<=5; level=level+1) begin : tree
            localparam integer NODES = 32>>level;
            wire [28:0] vote [0:NODES-1];
            for (genvar i=0; i<NODES; i=i+1) begin : node
                if (level==0) begin : leaves
                    if (i<25) assign vote[i] = {4'b0,keep0[i],taps0[24*i +: 24]};
                    else assign vote[i] = 0;
                end else begin : reduce
                    wire [28:0] result = merge_votes(tree[level-1].vote[2*i], tree[level-1].vote[2*i+1]);
                    if (level==3) begin : pipeline
                        reg [28:0] q;
                        always @(posedge aclk) if (advance) q <= result;
                        assign vote[i] = q;
                    end else assign vote[i] = result;
                end
            end
        end
        reg [599:0] taps1, taps2;
        reg [23:0] candidate2;
        always @(posedge aclk) if (advance) begin
            taps1 <= taps0;
            taps2 <= taps1;
            candidate2 <= tree[5].vote[0][23:0];
        end

        wire [23:0] center2 = taps2[24*12 +: 24];
        reg [2:0] majority_row [0:4], center_row [0:4], eligible_row [0:4];
        for (genvar r=0; r<5; r=r+1) begin : count_row
            wire [4:0] a,b;
            wire [4:0] eligible = keep2[5*r +: 5];
            for (genvar c=0; c<5; c=c+1) begin : sample
                wire [23:0] rgb = taps2[24*(5*r+c) +: 24];
                assign a[c] = eligible[c] && rgb==candidate2;
                assign b[c] = eligible[c] && rgb==center2;
            end
            always @(posedge aclk) if (advance) begin
                eligible_row[r] <= 3'(eligible[0])+3'(eligible[1])+3'(eligible[2])+
                                   3'(eligible[3])+3'(eligible[4]);
                majority_row[r] <= 3'(a[0])+3'(a[1])+3'(a[2])+3'(a[3])+3'(a[4]);
                center_row[r] <= 3'(b[0])+3'(b[1])+3'(b[2])+3'(b[3])+3'(b[4]);
            end
        end
        wire [4:0] n_majority = 5'(majority_row[0])+5'(majority_row[1])+5'(majority_row[2])+
                                5'(majority_row[3])+5'(majority_row[4]);
        wire [4:0] n_center = 5'(center_row[0])+5'(center_row[1])+5'(center_row[2])+
                              5'(center_row[3])+5'(center_row[4]);
        wire [4:0] n_eligible = 5'(eligible_row[0])+5'(eligible_row[1])+5'(eligible_row[2])+
                                5'(eligible_row[3])+5'(eligible_row[4]);
        wire [5:0] twice_majority = {n_majority,1'b0};
        wire [6:0] triple_center = {1'b0,n_center,1'b0} + {2'b0,n_center};
        reg [23:0] center3, candidate3, color4;
        always @(posedge aclk) if (advance) begin
            center3 <= center2;
            candidate3 <= candidate2;
            color4 <= twice_majority>{1'b0,n_eligible} &&
                      triple_center<{2'b0,n_eligible} ? candidate3 : center3;
        end
        assign chart_color = color4;
    end else begin : fast_chart
        reg [23:0] center [0:4];
        always @(posedge aclk) if (advance) begin
            center[0] <= taps[24*12 +: 24];
            for (integer i=1; i<5; i=i+1) center[i] <= center[i-1];
        end
        assign chart_color = center[4];
    end

    wire [23:0] portrait_color;
    matte_portrait_vote portrait_vote (.aclk(aclk), .advance(advance),
                                       .taps(taps), .color(portrait_color));
    always @(posedge aclk) begin
        if (!aresetn) valid_pipe <= 0;
        else if (advance) begin
            valid_pipe <= {valid_pipe[3:0],window_valid};
            chart_pipe <= {chart_pipe[3:0],profile[0]};
            sof_pipe <= {sof_pipe[3:0],window_user};
            eol_pipe <= {eol_pipe[3:0],window_last};
        end
    end
    assign m_rgb = chart_pipe[4] ? chart_color : portrait_color;
    assign m_chart = chart_pipe[4];
    assign m_valid = valid_pipe[4];
    assign m_user = sof_pipe[4];
    assign m_last = eol_pipe[4];
endmodule
