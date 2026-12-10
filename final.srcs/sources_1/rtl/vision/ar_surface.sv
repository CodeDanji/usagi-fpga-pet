// Find a stable, low-texture region in the lower half of the rotated VGA preview.
// Each candidate is a 40x40 patch in the 120x160 decimated image.
module ar_surface(
    input wire clk,rst,frame_start,frame_good,sample,
    input wire [7:0] source_col,
    input wire [6:0] source_row,
    input wire [7:0] luma,
    output wire [2:0] surface
);
    localparam [10:0] MIN_SMOOTH=1440; // 90% of a 40x40 patch
    reg [7:0] previous_row[0:159];
    reg [7:0] previous_col,above,left,current;
    reg [2:0] patch;
    reg compare;
    reg [10:0] smooth_count[1:6];
    wire [7:0] screen_y=8'd159-source_col;
    // The camera columns become vertical coordinates after rotation.
    wire [2:0] column=source_row<40?3'd1:(source_row<80?3'd2:3'd3);
    wire upper=screen_y>=80 && screen_y<120;
    wire lower=screen_y>=120 && screen_y<160;
    wire [7:0] dx=current>left?current-left:left-current;
    wire [7:0] dy=current>above?current-above:above-current;
    wire smooth=current>=20 && current<=224 && dx<=12 && dy<=12;
    reg [2:0] candidate,last_candidate;
    reg [1:0] consecutive;
    always @* begin
        candidate=0;
        // Hold the previous patch while it remains suitable. On acquisition
        // prefer the lower center, then its neighbors, then the upper row.
        if(last_candidate!=0 && smooth_count[last_candidate]>=MIN_SMOOTH)
            candidate=last_candidate;
        else if(smooth_count[5]>=MIN_SMOOTH) candidate=5;
        else if(smooth_count[4]>=MIN_SMOOTH) candidate=4;
        else if(smooth_count[6]>=MIN_SMOOTH) candidate=6;
        else if(smooth_count[2]>=MIN_SMOOTH) candidate=2;
        else if(smooth_count[1]>=MIN_SMOOTH) candidate=1;
        else if(smooth_count[3]>=MIN_SMOOTH) candidate=3;
    end
    assign surface=frame_good && candidate!=0 &&
        candidate==last_candidate && consecutive>=2 ? candidate : 3'd0;
    always @(posedge clk) if(sample) begin
        above<=previous_row[source_col];
        previous_row[source_col]<=luma;
        left<=previous_col;
        previous_col<=luma;
        current<=luma;
        patch<=column+(lower?3'd3:3'd0);
    end
    always @(posedge clk) begin
        if(rst || frame_start) begin
            compare<=0;
            for(integer i=1;i<=6;i=i+1) smooth_count[i]<=0;
            if(rst || !frame_good || candidate==0) begin
                last_candidate<=0;
                consecutive<=0;
            end else if(candidate!=last_candidate) begin
                last_candidate<=candidate;
                consecutive<=1;
            end else if(consecutive<3) consecutive<=consecutive+1'b1;
        end else begin
            compare<=sample && source_col!=0 && source_row!=0 && (upper || lower);
            if(compare && smooth) smooth_count[patch]<=smooth_count[patch]+1'b1;
        end
    end
endmodule
