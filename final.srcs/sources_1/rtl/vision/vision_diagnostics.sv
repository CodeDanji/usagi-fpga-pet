// Color: dominant per-pixel class in the central ROI, with a reject margin.
// Shape and direction are derived from a background-subtracted hand mask.
module vision_diagnostics #(
    parameter integer WIDTH=640,HEIGHT=480,
    parameter bit COLOR_DETECTION=1, WRIST_GESTURES=0
)(
    input wire clk,rst,frame_start,pixel_valid,frame_good,
    input wire [15:0] pixel,input wire [11:0] x,y,
    input wire command_valid,input wire [1:0] command,
    output wire [40:0] report,
    output reg [255:0] silhouette_frame,
    output wire [10:0] ar_anchor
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
    wire [4:0] hand_center_x,hand_center_y;
    wire [1:0] candidate;
    wire [3:0] finger_runs;
    wire [1:0] legacy_candidate;
    wire [3:0] legacy_runs;
    wire wrist_found,swipe_active;
    wire [2:0] swipe_stage,swipe_direction;
    wire [2:0] swipe_reason;
    reg [10:0] left_foreground,right_foreground;
    wire [1:0] exit_fragment=count>8 && count<24 ?
        {right_foreground+11'd3>=count,left_foreground+11'd3>=count}:2'b00;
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
        .edges(edges),.valid(hand_valid),.shape(legacy_candidate),.finger_runs(legacy_runs),
        .center_x(hand_center_x),.center_y(hand_center_y),
        .direction(displacement));

    reg [1:0] object_class,last_candidate,stable;
    reg [2:0] direction;
    reg [3:0] direction_age,last_edges,reported_runs;
    reg target_valid,exiting;
    reg [10:0] reported_area;
    wire [2:0] exit_direction=last_edges==4'b0001 ? 3'd2 : last_edges==4'b0010 ? 3'd3 : 3'd0;
    wire valid_analysis=frame_good && background_ready && !background_pending && analyzed;
    wire good_hand=valid_analysis && hand_valid;
    generate if(WRIST_GESTURES) begin: wrist_gestures
        wire pose_done;
        wire [1:0] pose;
        wrist_hand_pose wrist(.clk(clk),.clear(rst || frame_start),.start(hand_valid),
            .hand(hand),.done(pose_done),.wrist_found(wrist_found),.shape(pose),.finger_runs(finger_runs));
        assign candidate=pose_done?pose:2'd0;
        foreground_support support(.clk(clk),.rst(rst),.frame_start(frame_start),
            .valid_frame(good_hand),.start(hand_valid),.hand(hand),.anchor(ar_anchor));
        hand_swipe swipe(.clk(clk),.rst(rst),.frame_start(frame_start),
            .valid_frame(valid_analysis),.hand_valid(good_hand),.empty(count<=8),.fragment(exit_fragment),
            .center_x(hand_center_x),.center_y(hand_center_y),.edges(edges),
            .active(swipe_active),.stage(swipe_stage),.direction(swipe_direction),.reason(swipe_reason));
    end else begin: legacy_gestures
        assign candidate=legacy_candidate;
        assign finger_runs=legacy_runs;
        assign wrist_found=0;
        assign swipe_active=0;
        assign swipe_stage=0;
        assign swipe_direction=0;
        assign swipe_reason=0;
        assign ar_anchor=0;
    end endgenerate
    // Keep the fixed mailbox width and the color, direction and shape IDs.
    reg reported_wrist;
    assign report={reported_area,reported_runs,1'b0,reported_wrist,
        (WRIST_GESTURES ? swipe_direction!=0 : exiting),target_valid,background_ready,
        swipe_active,1'b0,swipe_stage,object_class,
        (WRIST_GESTURES ? swipe_direction : direction),
        (COLOR_DETECTION ? {color_percent,color_id} : {8'd0,swipe_reason})};
    always @(posedge clk) begin
        if(rst) begin
            background_ready<=0;background_pending<=0;capture_background<=0;background_frame<=0;
            count<=0;silhouette<=0;analyze<=0;silhouette_frame<=0;
            left_foreground<=0;right_foreground<=0;
            object_class<=0;last_candidate<=0;stable<=0;reported_area<=0;reported_runs<=0;
            reported_wrist<=0;
            direction<=0;direction_age<=0;target_valid<=0;last_edges<=0;exiting<=0;tracking<=0;
            reference_hand<=0;reference_area<=0;reference_width<=0;reference_height<=0;
        end else begin
            analyze<=0;
            if(command_valid && command==3) background_pending<=1;
            if(frame_start) begin
                count<=0;
                left_foreground<=0;right_foreground<=0;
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
                reported_wrist<=good_hand && wrist_found;
                for(integer row=0;row<16;row=row+1)
                    for(integer col=0;col<16;col=col+1)
                        silhouette_frame[row*16+col]<=valid_analysis &&
                            (hand[row*64+col*2] || hand[row*64+col*2+1] ||
                             hand[row*64+col*2+32] || hand[row*64+col*2+33]);

                if(!good_hand || candidate==0 || swipe_active) begin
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
                    if(!tracking || displacement==7) begin direction<=0;direction_age<=0;end
                    else if(displacement>=2) begin direction<=displacement;direction_age<=4;end
                    else if(direction_age!=0) direction_age<=direction_age-1'b1;
                    else direction<=0;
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
                if(foreground) begin
                    count<=count+1'b1;
                    if(gy[7:3]<=4) left_foreground<=left_foreground+1'b1;
                    if(gy[7:3]>=27) right_foreground<=right_foreground+1'b1;
                end
                // The rows below the ROI leave time to analyze it before VSYNC.
                if(address==1023 && background_ready) analyze<=1;
            end
        end
    end
endmodule

// Measure cross-sections of the largest component, starting at the lower
// boundary. An oblique wrist uses diagonal cross-sections through the hand.
module wrist_hand_pose(
    input wire clk,clear,start,
    input wire [1023:0] hand,
    output reg done,wrist_found,
    output reg [1:0] shape,
    output reg [3:0] finger_runs
);
    localparam IDLE=0,LOCATE=1,ALIGN=2,SCAN=3,PROFILE=4,CLASSIFY=5,FINISHED=6;
    reg [2:0] state;
    reg [4:0] column,depth,wrist_x,palm_x,palm_depth,last_filled;
    reg [5:0] wrist_width,palm_width,longest,run_length;
    reg [4:0] longest_center;
    reg [3:0] row_runs,previous_runs;
    reg row_clipped,finger_clipped,prior_hit;
    reg signed [2:0] slant;
    reg [5:0] outline[0:31],peak,low;
    reg falling;
    reg [3:0] valleys;
    wire [5:0] altitude=outline[column];
    wire [5:0] tip_floor={1'b0,palm_depth}+(palm_width>>2)+6'd2;
    wire [5:0] valley_floor=altitude<low?altitude:low;

    wire signed [7:0] lateral=$signed({3'b0,column})-8'sd16;
    wire signed [7:0] forward=$signed({3'b0,depth});
    wire signed [7:0] angled_lateral=slant>0?lateral:-lateral;
    wire signed [7:0] angled_forward=slant>0?forward:-forward;
    wire shallow=slant==1 || slant==-1;
    // Fixed-point inverse rotation with shallow and steep diagonals.
    wire signed [10:0] shallow_x=lateral*11'sd14+angled_forward*11'sd7+11'sd8;
    wire signed [10:0] shallow_y=angled_lateral*11'sd7-forward*11'sd14+11'sd8;
    wire signed [7:0] dx=slant==0?lateral:shallow?(shallow_x>>>4):
        (((lateral+angled_forward)*8'sd3+8'sd2)>>>2);
    wire signed [7:0] dy=slant==0?-forward:shallow?(shallow_y>>>4):
        (((angled_lateral-forward)*8'sd3+8'sd2)>>>2);
    wire signed [7:0] source_x=state==LOCATE?$signed({3'b0,column}):$signed({3'b0,wrist_x})+dx;
    wire signed [7:0] source_y=state==LOCATE?8'sd31-forward:8'sd31+dy;
    wire in_grid=source_x>=0 && source_x<=31 && source_y>=0 && source_y<=31;
    wire hit=in_grid && hand[{source_y[4:0],source_x[4:0]}];
    wire clips=hit && source_y==0;
    wire [5:0] current_run=hit?run_length+6'd1:6'd0;
    wire [3:0] runs=row_runs+{3'b0,(hit && !prior_hit)};
    wire [5:0] span=current_run>longest?current_run:longest;
    wire [4:0] center=current_run>longest?column-((current_run-6'd1)>>1):longest_center;
    wire signed [6:0] palm_offset=$signed({2'b0,palm_x})-$signed({2'b0,wrist_x});
    wire [6:0] offset_size=palm_offset<0?-palm_offset:palm_offset;

    always @(posedge clk) begin
        if(clear) begin
            state<=IDLE;column<=0;depth<=0;wrist_x<=0;palm_x<=0;
            wrist_width<=0;palm_width<=0;palm_depth<=0;last_filled<=0;
            longest<=0;longest_center<=0;run_length<=0;row_runs<=0;previous_runs<=0;
            prior_hit<=0;row_clipped<=0;finger_clipped<=0;slant<=0;
            done<=0;shape<=0;finger_runs<=0;wrist_found<=0;
            peak<=0;low<=0;falling<=0;valleys<=0;
        end else case(state)
            IDLE: if(start) state<=LOCATE;
            LOCATE,SCAN: begin
                if(state==SCAN) begin
                    if(hit) outline[column]<={1'b0,depth}+1'b1;
                    else if(depth==0) outline[column]<=0;
                end
                if(column!=31) begin
                    column<=column+1'b1;
                    prior_hit<=hit;run_length<=current_run;row_runs<=runs;
                    longest<=span;longest_center<=center;
                    row_clipped<=row_clipped || clips;
                end else begin
                    column<=0;depth<=depth+1'b1;
                    prior_hit<=0;run_length<=0;row_runs<=0;
                    longest<=0;longest_center<=0;row_clipped<=0;
                    if(state==LOCATE) begin
                        if(depth==0) begin
                            if(runs!=1 || span<2 || span>22) state<=CLASSIFY;
                            else begin wrist_x<=center;wrist_width<=span;end
                        end else if(depth>=5 && span>palm_width) begin
                            palm_width<=span;palm_x<=center;palm_depth<=depth;
                        end
                        if(depth==15) state<=ALIGN;
                    end else begin
                        if(span!=0) last_filled<=depth;
                        if(depth>=4 && depth<=20 && runs==1 && (span>palm_width ||
                            (span==palm_width && depth==palm_depth+5'd1))) begin
                            palm_width<=span;palm_depth<=depth;
                            finger_runs<=0;previous_runs<=0;finger_clipped<=0;
                        end else if(palm_width!=0 && depth>palm_depth+5'd1) begin
                            if(runs==previous_runs && runs>finger_runs) finger_runs<=runs;
                            previous_runs<=runs;
                            if(row_clipped || clips) finger_clipped<=1;
                        end
                        if(depth==31) state<=PROFILE;
                    end
                end
            end
            ALIGN: begin
                if(palm_width<6 || palm_width*4<wrist_width*3) state<=CLASSIFY;
                else begin
                    wrist_found<=1;
                    if(offset_size*4<palm_depth) slant<=0;
                    else if(offset_size*4<palm_depth*3) slant<=palm_offset<0?-3'sd1:3'sd1;
                    else slant<=palm_offset<0?-3'sd2:3'sd2;
                    palm_width<=0;palm_depth<=0;depth<=0;column<=0;
                    state<=SCAN;
                end
            end
            PROFILE: begin
                if(!falling) begin
                    if(altitude>=peak) peak<=altitude;
                    else if(peak>=altitude+6'd3) begin low<=altitude;falling<=1;end
                end else begin
                    low<=valley_floor;
                    if(altitude>=valley_floor+6'd3 && altitude>=tip_floor) begin
                        if(peak>=tip_floor) valleys<=valleys+1'b1;
                        peak<=altitude;falling<=0;
                    end
                end
                if(column==31) state<=CLASSIFY;
                else column<=column+1'b1;
            end
            CLASSIFY: begin
                done<=1;state<=FINISHED;
                if(wrist_found && !finger_clipped && palm_width>=6) begin
                    if((finger_runs>=4 && finger_runs<=5) ||
                        (valleys>=2 && palm_width>=9) ||
                        (finger_runs==3 && palm_width>=10)) shape<=2;
                    else if((finger_runs==2 || (valleys==1 && finger_runs<3)) &&
                        last_filled>=palm_depth+5'd2) shape<=3;
                    else if(valleys==0 && finger_runs<=1 &&
                        last_filled-palm_depth<=palm_width+6'd2) shape<=1;
                end
            end
            default: begin end
        endcase
    end
endmodule

// Find a short horizontal contact on the top of a foreground component.
// Compare adjacent rows for support, then require temporal stability.
module foreground_support(
    input wire clk,rst,frame_start,valid_frame,start,
    input wire [1023:0] hand,
    output wire [10:0] anchor
);
    reg scanning,finished,found,previous_row;
    reg [4:0] x,y,center,prior_x,anchor_x,anchor_y,last_x,last_y;
    reg [5:0] run_length,longest;
    reg [1:0] stable;
    wire hit=hand[{y,x}];
    wire [5:0] run_next=hit?run_length+1'b1:6'd0;
    wire [5:0] width=run_next>longest?run_next:longest;
    wire [4:0] midpoint=run_next>longest?x-((run_next-6'd1)>>1):center;
    wire [5:0] row_shift=midpoint>prior_x?midpoint-prior_x:prior_x-midpoint;
    wire near_prior={1'b0,anchor_x}+6'd2>={1'b0,last_x} &&
        {1'b0,last_x}+6'd2>={1'b0,anchor_x} && {1'b0,anchor_y}+6'd2>={1'b0,last_y} &&
        {1'b0,last_y}+6'd2>={1'b0,anchor_y};
    assign anchor=valid_frame && found && near_prior && stable>=2 ?
        {1'b1,anchor_x,anchor_y}:11'd0;
    always @(posedge clk) begin
        if(rst || frame_start) begin
            if(rst || !valid_frame || !found) begin
                stable<=0;last_x<=0;last_y<=0;
            end else begin
                last_x<=anchor_x;last_y<=anchor_y;
                if(!near_prior) stable<=1;
                else if(stable<3) stable<=stable+1'b1;
            end
            scanning<=0;finished<=0;found<=0;x<=0;y<=0;previous_row<=0;
            run_length<=0;longest<=0;center<=0;prior_x<=0;anchor_x<=0;anchor_y<=0;
        end else if(start && !finished && !scanning) scanning<=1;
        else if(scanning) begin
            if(x!=31) begin
                x<=x+1'b1;run_length<=run_next;longest<=width;center<=midpoint;
            end else begin
                x<=0;y<=y+1'b1;run_length<=0;longest<=0;center<=0;
                previous_row<=y>=4 && width>=6;prior_x<=midpoint;
                if(previous_row && width>=6 && row_shift<=2) begin
                    anchor_x<=prior_x;anchor_y<=y-1'b1;found<=1;
                    scanning<=0;finished<=1;
                end else if(y==23) begin scanning<=0;finished<=1;end
            end
        end
    end
endmodule

module hand_swipe(
    input wire clk,rst,frame_start,valid_frame,hand_valid,empty,
    input wire [1:0] fragment,
    input wire [4:0] center_x,center_y,
    input wire [3:0] edges,
    output wire active,
    output reg [2:0] stage,direction,reason
);
    localparam WAIT_EMPTY=0,READY=1,ENTERED=2,CENTER=3,OPPOSITE=4,LEAVING=5;
    reg left_to_right,empty_previous;
    reg [4:0] start_y,entry,furthest,height_excursion;
    reg [1:0] gap;
    reg [5:0] age;
    reg [2:0] direction_life;
    wire left_edge=!edges[1] && (center_x<=7 || (edges[0] && center_x<=10));
    wire right_edge=!edges[0] && (center_x>=24 || (edges[1] && center_x>=21));
    wire [4:0] progress=left_to_right?center_x:5'd31-center_x;
    wire [4:0] vertical_shift=center_y>start_y?center_y-start_y:start_y-center_y;
    wire [4:0] max_height=vertical_shift>height_excursion?vertical_shift:height_excursion;
    wire reverse={1'b0,progress}+6'd4<{1'b0,furthest};
    wire [5:0] distance={1'b0,progress}-{1'b0,entry};
    wire horizontal=progress>=entry && distance>=16 &&
        {max_height,1'b0}<=distance+6'd4;
    wire far_edge=left_to_right?right_edge:left_edge;
    wire exit_fragment=left_to_right?fragment[1]:fragment[0];
    assign active=stage>=ENTERED;
    always @(posedge clk) begin
        if(rst) begin
            stage<=WAIT_EMPTY;direction<=0;direction_life<=0;left_to_right<=0;
            empty_previous<=0;start_y<=0;entry<=0;furthest<=0;height_excursion<=0;
            age<=0;gap<=0;reason<=0;
        end else if(frame_start) begin
            if(!valid_frame) begin
                stage<=WAIT_EMPTY;direction<=0;direction_life<=0;empty_previous<=0;age<=0;
                gap<=0;reason<=1;
            end else begin
                empty_previous<=empty;
                if(direction_life!=0) direction_life<=direction_life-1'b1;
                else direction<=0;
                if(active) age<=age+1'b1;
                case(stage)
                    WAIT_EMPTY: if(empty && empty_previous) stage<=READY;
                    READY: if(!empty) begin
                        if(hand_valid && (left_edge || right_edge)) begin
                            stage<=ENTERED;left_to_right<=left_edge;start_y<=center_y;
                            entry<=left_edge?center_x:5'd31-center_x;
                            furthest<=left_edge?center_x:5'd31-center_x;
                            height_excursion<=0;age<=0;gap<=0;reason<=0;
                        end else begin stage<=WAIT_EMPTY;reason<=2;end
                    end
                    ENTERED,CENTER: begin
                        if(age>=36) begin stage<=WAIT_EMPTY;reason<=6;end
                        else if(!hand_valid) begin
                            if(empty || gap>=2) begin stage<=WAIT_EMPTY;reason<=3;end
                            else gap<=gap+1'b1;
                        end else if(reverse) begin stage<=WAIT_EMPTY;reason<=4;end
                        else begin
                            gap<=0;
                            if(progress>furthest) furthest<=progress;
                            height_excursion<=max_height;
                            // Two observations can straddle the center at low frame rates.
                            if(far_edge && progress>=entry && distance>=16) begin
                                if(horizontal) stage<=OPPOSITE;
                                else begin stage<=WAIT_EMPTY;reason<=5;end
                            end else if(stage==ENTERED && progress>=15) stage<=CENTER;
                        end
                    end
                    OPPOSITE: begin
                        if(age>=36) begin stage<=WAIT_EMPTY;reason<=6;end
                        else if(empty) begin stage<=LEAVING;gap<=0;end
                        else if(hand_valid && far_edge) gap<=0;
                        else if(exit_fragment && gap<2) gap<=gap+1'b1;
                        else begin stage<=WAIT_EMPTY;reason<=7;end
                    end
                    LEAVING: begin
                        if(empty) begin
                            direction<=left_to_right?3'd3:3'd2;
                            direction_life<=3;
                            stage<=READY;reason<=0;
                        end else if(age<36 && ((hand_valid && far_edge) || exit_fragment)) begin
                            stage<=OPPOSITE;gap<=exit_fragment?2'd1:2'd0;
                        end else begin stage<=WAIT_EMPTY;reason<=7;end
                    end
                    default: stage<=WAIT_EMPTY;
                endcase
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
    output wire [4:0] center_x,center_y,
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
    wire [5:0] sum_x={1'b0,left}+{1'b0,right},sum_y={1'b0,top}+{1'b0,bottom};
    assign center_x=sum_x[5:1];
    assign center_y=sum_y[5:1];
    assign valid=done && area>=24 && area<=768 && runner_up*2<area;
    wire [4:0] sx=scan[4:0],sy=scan[9:5];
    wire occupied=hand[scan],added=occupied && !reference_hand[scan];
    wire cleared=!occupied && reference_hand[scan];
    reg [10:0] added_count,cleared_count;
    reg [14:0] add_x,add_y,clear_x,clear_y;
    reg [5:0] row_pixels;
    reg [3:0] row_runs,prior_runs,peak_runs;
    reg prior_occupied,palm_row;
    reg [5:0] bottom_edge_pixels;
    wire [5:0] filled=row_pixels+occupied;
    wire [3:0] runs=row_runs+(occupied && !prior_occupied);
    wire [5:0] from_top={1'b0,sy}-{1'b0,top};
    wire upper=sy>top && sy<bottom && from_top*3<height*2;
    wire lower=sy>=top && sy<=bottom && from_top*2>=height;
    assign finger_runs=peak_runs;
    wire [11:0] box_area=width*height;
    // A narrow wrist can leave through the bottom while the hand remains visible.
    wire wrist_at_bottom=edges==4'b1000 && bottom_edge_pixels*2<=width &&
        bottom_edge_pixels!=0;
    always @* begin
        shape=0;
        if(valid && palm_row && (edges==0 || wrist_at_bottom)) begin
            if(peak_runs>=4 && peak_runs<=5) shape=2;
            else if(peak_runs==2) shape=3;
            else if(edges==0 && peak_runs<=1 && area*4>=box_area*3 && width*3>=height*2 && height*3>=width*2)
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
        direction=0;
        if(valid && reference_area!=0) begin
            if(area*4>reference_area*5 || reference_area*4>area*5 ||
               width>reference_width+2 || reference_width>width+2 ||
               height>reference_height+2 || reference_height>height+2 ||
               (added_count+cleared_count>=8 &&
                (added_count>cleared_count*2 || cleared_count>added_count*2)))
                direction=7; // Pose/scale change. Replace the reference without reporting a move.
            else if(added_count>=3 && cleared_count>=3 && (ax>=weight*2 || ay>=weight*2)) begin
                if(ax>=weight*2 && ax>=ay*2) direction=dx<0?2:3;
                else direction=7; // Re-anchor after a move outside the horizontal range.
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
            bottom_edge_pixels<=0;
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
                    if(sy==31) bottom_edge_pixels<=filled;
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
