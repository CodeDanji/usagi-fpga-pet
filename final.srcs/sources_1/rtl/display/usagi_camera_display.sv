module usagi_interaction(
    input wire clk,rst,frame_tick,
    input wire [1:0] requested_mode,
    input wire valid,
    input wire [15:0] frame_number,
    input wire [40:0] analysis,
    input wire surface_available,
    input wire command_valid,
    input wire [2:0] command,
    output reg [1:0] mode,player,opponent,
    output reg [2:0] photo_filter,
    output reg [5:0] phase,
    output reg [2:0] reaction_direction,
    output wire reaction_pose,
    output reg copying,
    output wire capture_now,
    output wire hold_preview,reacting,background_ready
);
    localparam [1:0] GAME=1,AR=2;
    reg [2:0] pending_command;
    reg armed,waiting_for_background;
    reg missing_hand_frame;
    reg [2:0] direction_previous;
    reg [15:0] observed_frame;
    localparam [7:0] SWIPE_FRAMES=128;
    reg [7:0] reaction_time;
    wire [7:0] reaction_elapsed=SWIPE_FRAMES-reaction_time;
    assign reaction_pose=reaction_elapsed[4];
    wire [1:0] shape=analysis[15:14];
    wire [2:0] direction=analysis[13:11];
    wire target=analysis[22];
    wire new_camera_frame=frame_number!=observed_frame;
    wire [2:0] next_command=command_valid?command:pending_command;
    wire photo_command=(next_command>=1 && next_command<=3) || next_command==5 || next_command==6;
    wire [2:0] selected_filter=next_command>=5?next_command-1'b1:next_command;
    assign capture_now=mode==AR && requested_mode==AR && photo_command &&
        photo_filter==0 && background_ready && valid && surface_available;
    wire release_photo=photo_command && selected_filter==photo_filter;
    assign hold_preview=mode==AR && requested_mode==AR &&
        (capture_now || copying);
    assign background_ready=valid && analysis[21] && !waiting_for_background;
    wire start_round=background_ready && armed && target && shape!=0 && !analysis[20] && reaction_time==0;
    wire motion_event=direction!=0 && direction!=direction_previous;
    assign reacting=reaction_time!=0 || opponent!=0;
    always @(posedge clk) begin
        if(rst) begin
            mode<=0;photo_filter<=0;player<=0;opponent<=0;phase<=0;
            copying<=0;
            pending_command<=0;armed<=0;waiting_for_background<=0;
            reaction_time<=0;reaction_direction<=0;
            direction_previous<=0;observed_frame<=0;missing_hand_frame<=0;
        end else begin
            if(command_valid) pending_command<=command;
            if(frame_tick) begin
                mode<=requested_mode;
                observed_frame<=frame_number;
                direction_previous<=direction;
                pending_command<=0;
                copying<=capture_now;
                phase<=phase+1'b1;
                if(requested_mode!=AR || mode!=AR || release_photo || next_command==4) photo_filter<=0;
                else if(capture_now || (photo_command && photo_filter!=0))
                    photo_filter<=selected_filter;
                if(mode!=GAME || requested_mode!=GAME || !valid || next_command==4 ||
                    opponent!=0 || start_round) begin
                    reaction_time<=0;reaction_direction<=0;
                end else if(motion_event) begin
                    reaction_time<=SWIPE_FRAMES;
                    reaction_direction<=direction;
                end else if(reaction_time!=0) reaction_time<=reaction_time-1'b1;
                if(mode!=GAME || requested_mode!=GAME || next_command==4 || !background_ready) begin
                    armed<=0;missing_hand_frame<=0;
                    player<=0;opponent<=0;
                    if(!analysis[21] || requested_mode==0) waiting_for_background<=0;
                    else if(next_command==4) waiting_for_background<=1;
                end else begin
                    if(new_camera_frame) begin
                        missing_hand_frame<=!target;
                        // Ignore one dropped hand detection and rearm only
                        // after two separate camera frames without a hand.
                        if(!target && missing_hand_frame) begin
                            player<=0;opponent<=0;armed<=1;
                        end
                    end
                    if(start_round) begin
                        player<=shape;
                        // Rock -> paper, paper -> scissors, scissors -> rock.
                        opponent<=shape==3?2'd1:shape+2'd1;
                        armed<=0;
                    end
                end
            end
        end
    end
endmodule

module usagi_camera_display(
    input wire clk,rst,frame_tick,
    input wire [11:0] x,y,
    input wire de_in,hs_in,vs_in,live,good,ready,failed,show_mask,
    input wire motion_ready,
    input wire [12:0] motion_count,
    input wire [15:0] frame_number,sensor_id,
    input wire [3:0] sensor_error,
    input wire [40:0] analysis,
    input wire [255:0] hand_mask,
    input wire [1:0] ui_mode,
    input wire [2:0] surface,
    input wire [10:0] foreground_anchor,
    input wire command_valid,
    input wire [2:0] command,
    input wire [31:0] video_pair,
    input wire video_odd,video_inside,
    output wire ar_view,hold_preview,activity,
    output reg [23:0] rgb,
    output reg de,hs,vs
);
    wire [1:0] mode,player,opponent;
    wire [2:0] photo_filter;
    wire [5:0] phase;
    wire [2:0] reaction_direction;
    wire reaction_pose;
    wire reacting,background_ready,copying,capture_now;
    wire valid=live && good;
    usagi_interaction interaction(.clk(clk),.rst(rst),.frame_tick(frame_tick),
        .requested_mode(ui_mode),.valid(valid),.frame_number(frame_number),.analysis(analysis),
        .surface_available(surface!=0 || foreground_anchor[10]),
        .command_valid(command_valid),.command(command),.mode(mode),
        .photo_filter(photo_filter),.player(player),.opponent(opponent),.phase(phase),
        .reaction_direction(reaction_direction),.reaction_pose(reaction_pose),.hold_preview(hold_preview),
        .reacting(reacting),.background_ready(background_ready),.copying(copying),.capture_now(capture_now));
    assign ar_view=mode==2;
    wire game=mode==1;
    wire surface_visible=background_ready && (surface!=0 || foreground_anchor[10]);
    assign activity=ar_view?surface_visible:(game?reacting:analysis[13:11]!=0);

    wire [11:0] live_anchor_x=foreground_anchor[10]?12'd122+{foreground_anchor[9:5],2'b0}:
        ((surface==1 || surface==4)?12'd116:((surface==3 || surface==6)?12'd252:12'd184));
    wire [11:0] live_anchor_y=foreground_anchor[10]?12'd176+{foreground_anchor[4:0],2'b0}:
        (surface>=4?12'd360:12'd280);
    wire photo_region=ar_view && x>=496 && x<736 && y>=80 && y<400;
    reg [11:0] photo_anchor_x,photo_anchor_y;
    reg [5:0] photo_phase;
    wire picture_valid;
    wire photo_visible=photo_filter!=0 && picture_valid && !copying;
    wire [11:0] anchor_x=photo_region?photo_anchor_x+12'd432:live_anchor_x;
    wire [11:0] anchor_y=photo_region?photo_anchor_y:live_anchor_y;
    wire [5:0] art_phase=photo_region?photo_phase:phase;
    wire [11:0] ar_sprite_x=anchor_x-68+(art_phase[4]?12'd8:12'd0);
    wire [11:0] ar_sprite_y=anchor_y-126-(art_phase[3]?12'd8:12'd0);
    wire [11:0] game_sprite_x=!reacting?12'd512:
        ((reaction_direction==2)?12'd480:((reaction_direction==3)?12'd544:12'd512));
    wire [11:0] sprite_x=ar_view?ar_sprite_x:game_sprite_x;
    wire [11:0] sprite_y=ar_view?ar_sprite_y:12'd210;
    wire [11:0] local_x=x-sprite_x,local_y=y-sprite_y;
    wire ar_subject=ar_view && (photo_region?photo_visible:(surface_visible && x>=64 && x<304));
    wire sprite_visible=(ar_subject || game) && local_x<128 && local_y<128;
    wire sprite_opaque;
    wire [23:0] sprite_rgb;
    usagi_sprite #(.ROUND_SPRITES(1)) art(.clk(clk),.happy(ar_view?art_phase[3]:reacting),
        .round_shape(game?opponent:2'd0),
        .x(local_x[6:0]),.y(local_y[6:0]),.opaque(sprite_opaque),.rgb(sprite_rgb));

    wire panel_on;
    wire [23:0] panel_rgb;
    vision_diagnostics_display #(.FINAL_MODES(1)) panel(.x(x),.y(y),.enabled(1'b1),
        .valid(valid),.analysis(analysis),.mode(mode),.player(player),.opponent(opponent),
        .surface_found(surface_visible),.photo_filter(photo_filter),.game_bg(background_ready),
        .reaction_direction(reacting?reaction_direction:3'd0),
        .mask(panel_on),.rgb(panel_rgb));
    wire roi_border=((x==120 || x==247) && y>=136 && y<264) ||
        ((y==136 || y==263) && x>=120 && x<248);
    wire [11:0] mask_x=x-120,mask_y=y-136;
    wire [7:0] mask_index={mask_y[6:3],mask_x[6:3]};
    wire shadow=ar_subject && x>=anchor_x-46 && x<=anchor_x+46 &&
        y>=anchor_y && y<anchor_y+4;
    // The two swipe animations use a moving paw over the normal sprite.
    wire wave=game && reacting && opponent==0 && reaction_direction==2;
    wire pat=game && reacting && opponent==0 && reaction_direction==3;
    wire paw=wave || pat;
    wire [1:0] paw_shape=wave?2'd2:2'd1;
    wire [11:0] paw_x=wave?(reaction_pose?12'd4:12'd12):12'd46;
    wire [11:0] paw_y=wave?(reaction_pose?12'd17:12'd31):(reaction_pose?12'd1:12'd11);
    wire [11:0] icon_x=local_x-paw_x,icon_y=local_y-paw_y;
    reg hand_icon;
    always @* begin
        hand_icon=0;
        case(paw_shape)
            1:hand_icon=(icon_x>=12 && icon_x<52 && icon_y>=20 && icon_y<48) ||
                (icon_x>=20 && icon_x<48 && icon_y>=44 && icon_y<60);
            2:hand_icon=(icon_x>=16 && icon_x<49 && icon_y>=28 && icon_y<56) ||
                (icon_x>=8 && icon_x<20 && icon_y>=34 && icon_y<44) ||
                (icon_x>=17 && icon_x<23 && icon_y>=18 && icon_y<34) ||
                (icon_x>=26 && icon_x<32 && icon_y>=8 && icon_y<34) ||
                (icon_x>=35 && icon_x<41 && icon_y>=11 && icon_y<34) ||
                (icon_x>=44 && icon_x<50 && icon_y>=21 && icon_y<34);
            default:begin end
        endcase
    end
    wire paw_pixel=paw && (hand_icon ||
        (wave && local_x>=36 && local_x<50 && local_y>=65 && local_y<101) ||
        (pat && local_x>=83 && local_x<96 && local_y>=30 && local_y<91));
    reg [23:0] background;
    reg overlay;
    always @* begin
        background=24'h182334;
        overlay=0;
        if(y>=20 && y<44) begin
            if(x>=24 && x<104) background=live?24'h36c878:24'hcc4050;
            if(x>=120 && x<200) background=good?24'h36c878:24'hcc4050;
            if(x>=216 && x<296) background=failed?24'hcc4050:(ready?24'h36c878:24'hffb830);
        end
        if(!ar_view && valid && roi_border) begin background=24'h30e8ff;overlay=1;end
        else if(mode==0 && show_mask && valid && mask_x<128 && mask_y<128) begin
            background=hand_mask[mask_index]?24'hffffff:24'h080c14;
            overlay=1;
        end
        if(mode==0 && y>=384 && y<400 && x>=80 && x<680) begin
            background=motion_ready && (x-80)*8<motion_count?24'hff50d0:24'h344359;
            if(x==110) background=24'hffffff;
        end
        if(mode==0 && y>=408 && y<424 && x>=80 && x<464)
            background=frame_number[(x-80)/24]?24'h76baff:24'h344359;
        if(mode==0 && y>=440 && y<452 && x>=24 && x<216)
            background=sensor_id[(x-24)/12]?24'h76baff:24'h344359;
        if(mode==0 && y>=440 && y<452 && x>=240 && x<288)
            background=sensor_error[(x-240)/12]?24'hff5060:24'h344359;
        if(ar_view && x>=496 && x<736 && y>=80 && y<400) background=24'h253348;
        if(panel_on) begin background=panel_rgb;overlay=1;end
    end
    wire [31:0] photo_pair;
    wire photo_odd,photo_inside;
    photo_comparison_buffer snapshot(.clk(clk),.rst(rst),.start_copy(capture_now && frame_tick),
        .copying(copying),.x(x),.y(y),.live_pair(video_pair),.live_inside(video_inside),
        .ready(picture_valid),.photo_pair(photo_pair),.photo_odd(photo_odd),.photo_inside(photo_inside));
    wire viewing_photo=ar_view && photo_visible && photo_inside;
    wire [31:0] visible_pair=viewing_photo?photo_pair:video_pair;
    wire visible_odd=viewing_photo?photo_odd:video_odd;
    wire [2:0] visible_filter=viewing_photo?photo_filter:3'd0;
    // Apply both filter lanes before selecting the displayed sample.
    (* keep="true" *) wire [23:0] filtered_even,filtered_odd;
    usagi_photo_filter even_filter(visible_pair[15:0],visible_filter,filtered_even);
    usagi_photo_filter odd_filter(visible_pair[31:16],visible_filter,filtered_odd);
    wire [23:0] filtered=visible_odd?filtered_odd:filtered_even;
    reg [23:0] bg_d,bg_dd,sprite_dd;
    reg cover_d,cover_dd,sprite_d,opaque_dd,shadow_d,shadow_dd;
    reg paw_d,paw_dd;
    reg de_d,de_dd,hs_d,hs_dd,vs_d,vs_dd;
    always @(posedge clk) begin
        bg_d<=background;bg_dd<=bg_d;cover_d<=overlay;cover_dd<=cover_d;
        sprite_d<=sprite_visible;opaque_dd<=sprite_d && sprite_opaque;sprite_dd<=sprite_rgb;
        shadow_d<=shadow;shadow_dd<=shadow_d;
        paw_d<=paw_pixel;paw_dd<=paw_d;
        if(capture_now && frame_tick) begin
            photo_anchor_x<=live_anchor_x;photo_anchor_y<=live_anchor_y;photo_phase<=phase;
        end
        de_d<=de_in;de_dd<=de_d;hs_d<=hs_in;hs_dd<=hs_d;vs_d<=vs_in;vs_dd<=vs_d;
        de<=de_dd;hs<=hs_dd;vs<=vs_dd;
        if(!de_dd) rgb<=0;
        else if(paw_dd) rgb<=24'hf3d88f;
        else if(opaque_dd) rgb<=sprite_dd;
        else if(cover_dd || (!viewing_photo && (!video_inside || !live))) rgb<=bg_dd;
        else if(shadow_dd) rgb<={1'b0,filtered[23:17],1'b0,filtered[15:9],1'b0,filtered[7:1]};
        else rgb<=filtered;
        if(rst) begin rgb<=0;de<=0;hs<=1;vs<=1;de_d<=0;de_dd<=0;end
    end
endmodule

module photo_comparison_buffer(
    input wire clk,rst,start_copy,copying,
    input wire [11:0] x,y,
    input wire [31:0] live_pair,
    input wire live_inside,
    output reg ready,
    output reg [31:0] photo_pair,
    output reg photo_odd,photo_inside
);
    (* ram_style="block" *) reg [31:0] memory[0:9599];
    reg [13:0] write_index;
    wire live_sample=x>=64 && x<304 && y>=80 && y<400 && x[1:0]==0 && !y[0];
    wire photo_region=x>=496 && x<736 && y>=80 && y<400;
    wire [11:0] photo_x=x-496,photo_y=y-80;
    wire [13:0] address=photo_region?(photo_y>>1)*60+(photo_x>>2):0;
    reg [31:0] read_pair;
    reg sample_d,sample_dd,odd_d,inside_d;
    always @(posedge clk) begin
        if(copying && sample_dd && live_inside && !ready) memory[write_index]<=live_pair;
        read_pair<=memory[address];photo_pair<=read_pair;
        sample_d<=live_sample;sample_dd<=sample_d;
        odd_d<=photo_x[1];photo_odd<=odd_d;
        inside_d<=photo_region;photo_inside<=inside_d;
        if(rst || start_copy) begin write_index<=0;ready<=0;end
        else if(copying && sample_dd && live_inside && !ready) begin
            if(write_index==9599) ready<=1;
            else write_index<=write_index+1'b1;
        end
    end
endmodule

module usagi_photo_filter(
    input wire [15:0] pixel,
    input wire [2:0] filter,
    output reg [23:0] rgb
);
    wire [7:0] red={pixel[15:11],pixel[15:13]};
    wire [7:0] raw_green={pixel[10:5],pixel[10:9]};
    wire [7:0] blue={pixel[4:0],pixel[4:2]};
    wire [8:0] rb={1'b0,red}+{1'b0,blue};
    wire [7:0] neutral=rb[8:1];
    wire [7:0] corrected_green=raw_green>neutral?
        raw_green-((raw_green-neutral)>>1):raw_green;
    wire [7:0] mono=(red>>2)+(raw_green>>1)+(blue>>2);
    always @* case(filter)
        1:rgb={red+((8'd255-red)>>2),raw_green,blue-(blue>>2)};
        2:rgb={red-(red>>2),raw_green,blue+((8'd255-blue)>>2)};
        3:rgb={mono,mono,mono};
        4:rgb={red,corrected_green,blue};
        default:rgb={red,raw_green,blue};
    endcase
endmodule
