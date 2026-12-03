// Color: dominant per-pixel class in the central ROI, with a reject margin.
// Shape and direction are derived from a background-subtracted hand mask.
module vision_diagnostics #(
    parameter integer WIDTH=640,HEIGHT=480
)(
    input wire clk,rst,frame_start,pixel_valid,frame_good,
    input wire [15:0] pixel,input wire [11:0] x,y,
    input wire command_valid,input wire [1:0] command,
    output wire [40:0] report,
    output reg [255:0] silhouette_frame
);
    // Command 3 captures an empty background.
    localparam SIDE=256, X0=WIDTH/2-128,Y0=HEIGHT/2-128;
    localparam COLOR_AREA=(WIDTH/8)*(HEIGHT/8);
    reg background_ready;
    reg [10:0] count;
    wire target,sample,foreground;
    wire [7:0] r={pixel[15:11],pixel[15:13]},g={pixel[10:5],pixel[10:9]},b={pixel[4:0],pixel[4:2]};
    wire [7:0] hi=r>g?(r>b?r:b):(g>b?g:b);
    wire [7:0] lo=r<g?(r<b?r:b):(g<b?g:b);
    reg [3:0] pixel_class;
    always @* begin
        pixel_class=0;
        if(hi<48) pixel_class=1;                         // black
        else if(hi-lo<32) pixel_class=lo>=180?2:3;       // white / gray
        else if(r>=160 && g>=140 && b<=100 && {1'b0,r}>{1'b0,b}+60 && {1'b0,g}>{1'b0,b}+50) pixel_class=6;
        else if(r>=120 && g>=60 && g*4<r*3 && r>g && {1'b0,r}>{1'b0,b}+48) pixel_class=5; // orange
        else if({1'b0,r}>{1'b0,g}+40 && {1'b0,r}>{1'b0,b}+40) pixel_class=4;
        else if({1'b0,g}>{1'b0,r}+32 && {1'b0,g}>{1'b0,b}+24) pixel_class=7;
        else if({1'b0,b}>{1'b0,r}+40 && {1'b0,b}>{1'b0,g}+24) pixel_class=9;
        else if(g>=80 && b>=80 && {1'b0,g}>{1'b0,r}+32 && {1'b0,b}>{1'b0,r}+32) pixel_class=8;
        else if(r>=80 && b>=80 && {1'b0,r}>{1'b0,g}+32 && {1'b0,b}>{1'b0,g}+32) pixel_class=10;
    end
    reg [12:0] histogram[0:10];
    reg [10:0] foreground_histogram[0:10];
    reg [12:0] best,second;
    reg [3:0] winner;
    reg [6:0] percentage;
    wire [12:0] color_denominator=background_ready?{2'd0,count}:COLOR_AREA;
    integer i;
    always @* begin
        best=0;second=0;winner=0;
        for(integer k=1;k<=10;k=k+1) begin
            if((background_ready?foreground_histogram[k]:histogram[k])>best) begin
                second=best;best=background_ready?foreground_histogram[k]:histogram[k];winner=k;
            end else if((background_ready?foreground_histogram[k]:histogram[k])>second)
                second=background_ready?foreground_histogram[k]:histogram[k];
        end
        percentage=0;
        for(integer k=1;k<=10;k=k+1)
            if(color_denominator!=0 && best*10>=color_denominator*k) percentage=k*10;
    end
    reg [3:0] color_id;
    reg [6:0] color_percent;
    wire color_sample=pixel_valid && x>=WIDTH/4 && x<3*WIDTH/4 &&
        y>=HEIGHT/4 && y<3*HEIGHT/4 && x[1:0]==0 && y[1:0]==0;
    always @(posedge clk) begin
        if(rst) begin
            for(i=0;i<=10;i=i+1) histogram[i]<=0;
            for(i=0;i<=10;i=i+1) foreground_histogram[i]<=0;
            color_id<=0;color_percent<=0;
        end else if(frame_start) begin
            color_id<=frame_good && (!background_ready || target) && color_denominator!=0 &&
                best*5>=color_denominator*2 && (best-second)*10>=color_denominator?winner:0;
            color_percent<=frame_good && (!background_ready || target)?percentage:0;
            for(i=0;i<=10;i=i+1) histogram[i]<=0;
            for(i=0;i<=10;i=i+1) foreground_histogram[i]<=0;
        end else begin
            if(color_sample) histogram[pixel_class]<=histogram[pixel_class]+1'b1;
            if(sample && foreground) foreground_histogram[pixel_class]<=foreground_histogram[pixel_class]+1'b1;
        end
    end

    // Sample sixteen points per 8x8 cell. Keep the published LCD grid at 16x16.
    wire [11:0] gx=x-X0,gy=y-Y0;
    wire tap=pixel_valid && x>=X0 && x<X0+SIDE && y>=Y0 && y<Y0+SIDE &&
        !gx[0] && !gy[0];
    wire first_tap=gx[2:1]==0 && gy[2:1]==0;
    assign sample=tap && gx[2:1]==3 && gy[2:1]==3;
    wire [4:0] column=gx[7:3];
    wire [9:0] address={gy[7:3],gx[7:3]};
    reg [11:0] red_sum[0:31],green_sum[0:31],blue_sum[0:31];
    wire [11:0] red_total=(first_tap?12'd0:red_sum[column])+r;
    wire [11:0] green_total=(first_tap?12'd0:green_sum[column])+g;
    wire [11:0] blue_total=(first_tap?12'd0:blue_sum[column])+b;
    always @(posedge clk) if(tap) begin
        red_sum[column]<=red_total;
        green_sum[column]<=green_total;
        blue_sum[column]<=blue_total;
    end
    wire [7:0] ar=red_total[11:4],ag=green_total[11:4],ab=blue_total[11:4];
    (* ram_style="distributed" *) reg [23:0] background_low[0:1023],background_high[0:1023];
    reg [2:0] background_frame;
    reg capture_background,background_pending,analyze;
    reg [1023:0] silhouette;
    wire [7:0] lr,lg,lb,hr,hg,hb;
    assign {lr,lg,lb}=background_low[address];
    assign {hr,hg,hb}=background_high[address];
    function automatic outside_range(input [7:0] value,low,high);
        outside_range=({1'b0,value}+9'd24<{1'b0,low}) ||
                      ({1'b0,high}+9'd24<{1'b0,value});
    endfunction
    assign foreground=background_ready &&
        (outside_range(ar,lr,hr) || outside_range(ag,lg,hg) || outside_range(ab,lb,hb));
    assign target=count>=24 && count<=768;

    wire analyzed;
    wire [1023:0] hand;
    wire [10:0] hand_area;
    wire [5:0] hand_width,hand_height;
    wire [3:0] edges;
    wire hand_valid;
    wire [1:0] candidate;
    wire [3:0] finger_runs;
    wire [2:0] displacement;
    reg [1023:0] reference_hand;
    reg [10:0] reference_area;
    reg [5:0] reference_width,reference_height;
    reg tracking;
    hand_mask_analysis hand_analysis(
        .clk(clk),.clear(rst || frame_start),.start(analyze),.silhouette(silhouette),
        .reference_hand(reference_hand),.reference_area(reference_area),
        .reference_width(reference_width),.reference_height(reference_height),
        .done(analyzed),.hand(hand),.area(hand_area),.width(hand_width),.height(hand_height),
        .edges(edges),.valid(hand_valid),.shape(candidate),.finger_runs(finger_runs),
        .direction(displacement));

    reg [1:0] object_class,last_candidate,stable;
    reg [2:0] direction;
    reg [3:0] direction_age,last_edges,reported_runs;
    reg target_valid,exiting;
    reg [10:0] reported_area;
    wire [2:0] exit_direction=last_edges==4'b0001 ? 3'd2 : last_edges==4'b0010 ? 3'd3 :
        last_edges==4'b0100 ? 3'd4 : last_edges==4'b1000 ? 3'd5 : 3'd0;
    wire valid_analysis=frame_good && background_ready && !background_pending && analyzed;
    wire good_hand=valid_analysis && hand_valid;
    // Keep the fixed mailbox width and the color, direction and shape IDs.
    assign report={reported_area,reported_runs,2'd0,exiting,target_valid,background_ready,5'd0,
        object_class,direction,color_percent,color_id};
    always @(posedge clk) begin
        if(rst) begin
            background_ready<=0;background_pending<=0;capture_background<=0;background_frame<=0;
            count<=0;silhouette<=0;analyze<=0;silhouette_frame<=0;
            object_class<=0;last_candidate<=0;stable<=0;reported_area<=0;reported_runs<=0;
            direction<=0;direction_age<=0;target_valid<=0;last_edges<=0;exiting<=0;tracking<=0;
            reference_hand<=0;reference_area<=0;reference_width<=0;reference_height<=0;
        end else begin
            analyze<=0;
            if(command_valid && command==3) background_pending<=1;
            if(frame_start) begin
                count<=0;
                silhouette<=0;
                capture_background<=background_pending ||
                    (capture_background && !(frame_good && background_frame==7));
                if(background_pending) begin
                    background_pending<=command_valid && command==3;
                    background_frame<=0;
                    background_ready<=0;
                end else if(capture_background) begin
                    if(!frame_good) background_frame<=0;
                    else if(background_frame==7) background_ready<=1;
                    else background_frame<=background_frame+1'b1;
                end

                target_valid<=good_hand;
                reported_area<=valid_analysis?hand_area:0;
                reported_runs<=good_hand?finger_runs:0;
                for(integer row=0;row<16;row=row+1)
                    for(integer col=0;col<16;col=col+1)
                        silhouette_frame[row*16+col]<=valid_analysis &&
                            (hand[row*64+col*2] || hand[row*64+col*2+1] ||
                             hand[row*64+col*2+32] || hand[row*64+col*2+33]);

                if(!good_hand || candidate==0) begin
                    object_class<=0;last_candidate<=0;stable<=0;
                end else if(candidate!=last_candidate) begin
                    object_class<=0;last_candidate<=candidate;stable<=1;
                end else if(stable>=2) begin object_class<=candidate;stable<=3;end
                else stable<=stable+1'b1;

                if(good_hand) begin
                    last_edges<=edges;
                    tracking<=1;
                    exiting<=0;
                    // Keep the reference through small changes so slow translations can accumulate.
                    if(!tracking || displacement>=2) begin
                        reference_hand<=hand;reference_area<=hand_area;
                        reference_width<=hand_width;reference_height<=hand_height;
                    end
                    if(!tracking) begin direction<=1;direction_age<=0;end
                    else if(displacement==7) begin direction<=1;direction_age<=0;end
                    else if(displacement>=2) begin direction<=displacement;direction_age<=4;end
                    else if(direction_age!=0) direction_age<=direction_age-1'b1;
                    else direction<=1;
                end else begin
                    tracking<=0;last_edges<=0;
                    if(valid_analysis && count<24 && tracking && exit_direction!=0 &&
                        direction==exit_direction && direction_age!=0) begin
                        direction<=exit_direction;direction_age<=4;exiting<=1;
                    end else if(valid_analysis && count<24 && exiting && direction_age!=0)
                        direction_age<=direction_age-1'b1;
                    else begin direction<=0;direction_age<=0;exiting<=0;end
                end
            end else if(sample) begin
                if(capture_background) begin
                    background_low[address]<={
                        (background_frame==0 || ar<lr)?ar:lr,
                        (background_frame==0 || ag<lg)?ag:lg,
                        (background_frame==0 || ab<lb)?ab:lb};
                    background_high[address]<={
                        (background_frame==0 || ar>hr)?ar:hr,
                        (background_frame==0 || ag>hg)?ag:hg,
                        (background_frame==0 || ab>hb)?ab:hb};
                end
                // Match the preview orientation while retaining sensor-order sampling.
                silhouette[{~gx[7:3],gy[7:3]}]<=foreground;
                if(foreground) count<=count+1'b1;
                // The rows below the ROI leave time to analyze it before VSYNC.
                if(address==1023 && background_ready) analyze<=1;
            end
        end
    end
endmodule

// Four-connected flood fill with a bounded queue, followed by raster shape
// features and comparison of the occupied/cleared sides of the hand mask.
module hand_mask_analysis(
    input wire clk,clear,start,
    input wire [1023:0] silhouette,reference_hand,
    input wire [10:0] reference_area,
    input wire [5:0] reference_width,reference_height,
    output reg done,
    output reg [1023:0] hand,
    output reg [10:0] area,
    output wire [5:0] width,height,
    output wire [3:0] edges,
    output wire valid,
    output reg [1:0] shape,
    output wire [3:0] finger_runs,
    output reg [2:0] direction
);
    localparam IDLE=0,FIND=1,POP=2,VISIT=3,COMPONENT=4,FEATURE=5;
    reg [2:0] state;
    reg [1023:0] seen,component;
    (* ram_style="block" *) reg [9:0] queue[0:1023];
    reg [10:0] head,tail;
    reg [9:0] scan,point;
    reg [1:0] side;
    reg [10:0] runner_up;
    reg [4:0] min_x,max_x,min_y,max_y,left,right,top,bottom;
    wire [4:0] px=point[4:0],py=point[9:5];
    reg [9:0] neighbor;
    reg neighbor_valid;
    always @* begin
        case(side)
            0:begin neighbor=point-10'd1;neighbor_valid=px!=0;end
            1:begin neighbor=point+10'd1;neighbor_valid=px!=31;end
            2:begin neighbor=point-10'd32;neighbor_valid=py!=0;end
            default:begin neighbor=point+10'd32;neighbor_valid=py!=31;end
        endcase
    end
    wire seed=state==FIND && silhouette[scan] && !seen[scan];
    wire visit=state==VISIT && neighbor_valid && silhouette[neighbor] && !seen[neighbor];
    always @(posedge clk) begin
        if(seed) queue[0]<=scan;
        else if(visit) queue[tail[9:0]]<=neighbor;
        if(state==POP) point<=queue[head[9:0]];
    end

    assign width={1'b0,right}-{1'b0,left}+1'b1;
    assign height={1'b0,bottom}-{1'b0,top}+1'b1;
    assign edges={bottom==31,top==0,right==31,left==0};
    assign valid=done && area>=24 && area<=768 && runner_up*2<area;
    wire [4:0] sx=scan[4:0],sy=scan[9:5];
    wire occupied=hand[scan],added=occupied && !reference_hand[scan];
    wire cleared=!occupied && reference_hand[scan];
    reg [10:0] added_count,cleared_count;
    reg [14:0] add_x,add_y,clear_x,clear_y;
    reg [5:0] row_pixels;
    reg [3:0] row_runs,prior_runs,peak_runs;
    reg prior_occupied,palm_row;
    wire [5:0] filled=row_pixels+occupied;
    wire [3:0] runs=row_runs+(occupied && !prior_occupied);
    wire [5:0] from_top={1'b0,sy}-{1'b0,top};
    wire upper=sy>top && sy<bottom && from_top*3<height*2;
    wire lower=sy>=top && sy<=bottom && from_top*2>=height;
    assign finger_runs=peak_runs;
    wire [11:0] box_area=width*height;
    always @* begin
        shape=0;
        if(valid && edges==0 && palm_row) begin
            if(peak_runs>=4 && peak_runs<=5) shape=2;
            else if(peak_runs==2) shape=3;
            else if(peak_runs<=1 && area*4>=box_area*3 && width*3>=height*2 && height*3>=width*2)
                shape=1;
        end
    end

    // Difference of the two change centroids, expressed without division.
    wire [21:0] weight=added_count*cleared_count;
    wire signed [26:0] dx=$signed({1'b0,(26'(add_x)*26'(cleared_count))})-
        $signed({1'b0,(26'(clear_x)*26'(added_count))});
    wire signed [26:0] dy=$signed({1'b0,(26'(add_y)*26'(cleared_count))})-
        $signed({1'b0,(26'(clear_y)*26'(added_count))});
    wire [26:0] ax=dx<0?-dx:dx,ay=dy<0?-dy:dy;
    always @* begin
        direction=1;
        if(valid && reference_area!=0) begin
            if(area*4>reference_area*5 || reference_area*4>area*5 ||
               width>reference_width+2 || reference_width>width+2 ||
               height>reference_height+2 || reference_height>height+2 ||
               (added_count+cleared_count>=8 &&
                (added_count>cleared_count*2 || cleared_count>added_count*2)))
                direction=7; // Pose/scale change. Replace the reference without reporting a move.
            else if(added_count>=3 && cleared_count>=3 && (ax>=weight*2 || ay>=weight*2)) begin
                if(ax>=ay*2) direction=dx<0?2:3;
                else if(ay>=ax*2) direction=dy<0?4:5;
                else direction=6;
            end
        end
    end

    always @(posedge clk) begin
        if(clear) begin
            state<=IDLE;done<=0;scan<=0;seen<=0;component<=0;hand<=0;
            head<=0;tail<=0;side<=0;area<=0;runner_up<=0;
            min_x<=31;min_y<=31;max_x<=0;max_y<=0;left<=0;right<=0;top<=0;bottom<=0;
            added_count<=0;cleared_count<=0;add_x<=0;add_y<=0;clear_x<=0;clear_y<=0;
            row_pixels<=0;row_runs<=0;prior_runs<=0;peak_runs<=0;prior_occupied<=0;palm_row<=0;
        end else case(state)
            IDLE: if(start) state<=FIND;
            FIND: if(seed) begin
                seen[scan]<=1;
                component<=1024'd1<<scan;
                head<=0;tail<=1;
                min_x<=31;min_y<=31;max_x<=0;max_y<=0;
                state<=POP;
            end else if(scan==1023) begin scan<=0;state<=FEATURE;end
            else scan<=scan+1'b1;
            POP: begin side<=0;state<=VISIT;end
            VISIT: begin
                if(visit) begin
                    seen[neighbor]<=1;component[neighbor]<=1;tail<=tail+1'b1;
                end
                if(side==0) begin
                    if(px<min_x) min_x<=px;
                    if(px>max_x) max_x<=px;
                    if(py<min_y) min_y<=py;
                    if(py>max_y) max_y<=py;
                end
                if(side==3) begin
                    head<=head+1'b1;
                    state<=(head+1'b1==tail && !visit)?COMPONENT:POP;
                end else side<=side+1'b1;
            end
            COMPONENT: begin
                if(tail>area) begin
                    runner_up<=area;area<=tail;hand<=component;
                    left<=min_x;right<=max_x;top<=min_y;bottom<=max_y;
                end else if(tail>runner_up) runner_up<=tail;
                state<=FIND;
            end
            FEATURE: begin
                if(added) begin added_count<=added_count+1'b1;add_x<=add_x+sx;add_y<=add_y+sy;end
                if(cleared) begin cleared_count<=cleared_count+1'b1;clear_x<=clear_x+sx;clear_y<=clear_y+sy;end
                prior_occupied<=occupied;
                row_runs<=runs;
                row_pixels<=filled;
                if(sx==31) begin
                    if(upper && runs==prior_runs && runs>peak_runs) peak_runs<=runs;
                    prior_runs<=upper?runs:0;
                    if(lower && runs==1 && filled*2>=width) palm_row<=1;
                    prior_occupied<=0;row_runs<=0;row_pixels<=0;
                end
                if(scan==1023) begin done<=1;state<=IDLE;end
                else scan<=scan+1'b1;
            end
            default: state<=IDLE;
        endcase
    end
endmodule
