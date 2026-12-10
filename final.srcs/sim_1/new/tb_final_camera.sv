`timescale 1ns/1ps
module tb_final_camera;
    reg clk=0;
    always #5 clk=~clk;
    reg rst=1,frame_tick=0,valid=1;
    reg [40:0] analysis=0;
    reg [1:0] ui_mode=0;
    reg [2:0] command=0,display_surface=0;
    reg command_valid=0,odd_pixel=0;
    reg [31:0] video_pair={16'h001f,16'h07e0};
    reg [11:0] x=300,y=120;
    reg [15:0] camera_frame_number=0;
    wire ar_view,hold_preview,activity;
    wire [23:0] rgb;
    usagi_camera_display display(.clk(clk),.rst(rst),.frame_tick(frame_tick),.x(x),.y(y),
        .de_in(1'b1),.hs_in(1'b1),.vs_in(1'b1),.live(valid),.good(valid),
        .ready(1'b1),.failed(1'b0),.show_mask(1'b0),.motion_ready(1'b1),
        .motion_count(13'd0),.frame_number(camera_frame_number),.sensor_id(16'd0),.sensor_error(4'd0),
        .analysis(analysis),.hand_mask(256'd0),.ui_mode(ui_mode),.surface(display_surface),
        .foreground_anchor(11'd0),
        .command_valid(command_valid),.command(command),.video_pair(video_pair),
        .video_odd(odd_pixel),.video_inside(1'b1),.ar_view(ar_view),.hold_preview(hold_preview),
        .activity(activity),.rgb(rgb),.de(),.hs(),.vs());

    reg scan_rst=1,frame_start=0,frame_good=1,sample=0;
    reg [7:0] source_col,luma;
    reg [6:0] source_row;
    wire [2:0] surface;
    ar_surface scan(.clk(clk),.rst(scan_rst),.frame_start(frame_start),.frame_good(frame_good),
        .sample(sample),.source_col(source_col),.source_row(source_row),.luma(luma),.surface(surface));

    reg gesture_clear=1,pose_start=0,swipe_tick=0,swipe_valid=1,swipe_hand=0,swipe_empty=1;
    reg [1023:0] pose_mask=0;
    reg [4:0] swipe_x=0,swipe_y=0;
    reg [3:0] swipe_edges=0;
    reg [1:0] swipe_fragment=0;
    wire pose_done,wrist_found;
    wire [1:0] wrist_shape;
    wire [2:0] swipe_stage,swipe_direction,swipe_reason;
    reg button_rst=1,buttons_enabled=1;
    reg [5:0] keys_pressed=0;
    reg [2:0] last_button_command=0;
    wire button_valid;
    wire [2:0] button_command;
    integer button_count=0;
    ar_photo_buttons #(.DEBOUNCE_CYCLES(2)) filter_keys(
        .clk(clk),.rst(button_rst),.enabled(buttons_enabled),.arm(1'b1),
        .pressed(keys_pressed),.command_valid(button_valid),.command(button_command));
    always @(posedge clk) if(button_valid) begin
        button_count<=button_count+1;
        last_button_command<=button_command;
    end
    wrist_hand_pose wrist_test(.clk(clk),.clear(gesture_clear),.start(pose_start),.hand(pose_mask),
        .done(pose_done),.wrist_found(wrist_found),.shape(wrist_shape),.finger_runs());
    hand_swipe swipe_test(.clk(clk),.rst(gesture_clear),.frame_start(swipe_tick),
        .valid_frame(swipe_valid),.hand_valid(swipe_hand),.empty(swipe_empty),.fragment(swipe_fragment),
        .center_x(swipe_x),.center_y(swipe_y),.edges(swipe_edges),
        .active(),.stage(swipe_stage),.direction(swipe_direction),.reason(swipe_reason));

    reg gesture_rst=1,gesture_fs=0,gesture_pv=0,gesture_command=0;
    reg [15:0] gesture_pixel=0;
    reg [11:0] gesture_x=0,gesture_y=0;
    wire [40:0] gesture_report;
    wire [10:0] gesture_anchor;
    reg [10:0] sampled_anchor=0;
    vision_diagnostics #(.COLOR_DETECTION(0),.WRIST_GESTURES(1)) gesture_pipeline(
        .clk(clk),.rst(gesture_rst),.frame_start(gesture_fs),.pixel_valid(gesture_pv),
        .frame_good(1'b1),.pixel(gesture_pixel),.x(gesture_x),.y(gesture_y),
        .command_valid(gesture_command),.command(2'd3),.report(gesture_report),
        .silhouette_frame(),.ar_anchor(gesture_anchor));

    reg pclk=0;
    always #13 pclk=~pclk;
    reg bank_rst=1,bank_hold=0,href=0,vsync=0;
    reg [7:0] data=0;
    reg [11:0] bank_x=64;
    wire [31:0] bank_pair;
    wire bank_odd,bank_inside;
    wire [15:0] bank_pixel;
    camera_pipeline #(.WIDTH(32),.HEIGHT(16),.FINAL_MODES(1)) bank(
        .core_clk(clk),.core_rst(bank_rst),.pclk(pclk),.cam_rst(bank_rst),.configured(1'b1),
        .data(data),.href(href),.vsync(vsync),.command_valid(1'b0),.command(2'b0),
        .pixel_clk(clk),.pixel_rst(bank_rst),.frame_tick(1'b1),.lcd_x(bank_x),.lcd_y(12'd80),
        .ar_view(1'b1),.hold_preview(bank_hold),.preview_pair(bank_pair),.preview_odd(bank_odd),
        .preview_pixel(bank_pixel),.preview_inside(bank_inside));

    task tick(input [2:0] next_command,input bit new_camera_frame=1);
        @(negedge clk);
        command=next_command;command_valid=next_command!=0;
        if(new_camera_frame) camera_frame_number=camera_frame_number+1'b1;
        @(negedge clk);
        command_valid=0;frame_tick=1;
        @(negedge clk);
        frame_tick=0;
        repeat(4) @(negedge clk);
    endtask

    task camera_cycle(input [7:0] next_data,input bit next_href,next_vsync);
        @(negedge pclk);
        data=next_data;href=next_href;vsync=next_vsync;
    endtask

    task camera_frame(input [15:0] even_color,odd_color);
        reg [15:0] color;
        repeat(5) camera_cycle(0,0,1);
        camera_cycle(0,0,0);
        for(integer row=0;row<16;row=row+1) begin
            color=(row/4)%2==0?even_color:odd_color;
            for(integer col=0;col<32;col=col+1) begin
                camera_cycle(color[15:8],1,0);
                camera_cycle(color[7:0],1,0);
            end
            repeat(4) camera_cycle(0,0,0);
        end
    endtask

    task scan_frame(input bit flat,complete,input [2:0] expected);
        for(integer row=0;row<120;row=row+1) begin
            for(integer col=0;col<160;col=col+1) begin
                @(negedge clk);
                sample=1;source_col=col;source_row=row;
                luma=(flat && row>=40 && row<80 && col<40) ? 8'd96 :
                    ((row+col)%2==0?8'd32:8'd192);
            end
        end
        @(negedge clk);
        sample=0;
        repeat(2) @(negedge clk);
        frame_good=complete;frame_start=1;
        #1;
        if(surface!==expected) $fatal(1,"AR patch expected %0d, got %0d",expected,surface);
        @(negedge clk);
        frame_start=0;
    endtask

    task pose_case(input integer kind,bend,input bit disconnected,input [1:0] expected);
        integer start_y,start_x,px,py,w,palm_height,wrist_left;
        @(negedge clk);
        gesture_clear=1;
        pose_mask=0;
        start_y=kind==1?16:9;
        start_x=bend>0?5:(bend<0?13:8);
        w=kind==1?10:(kind==2?14:8);
        palm_height=kind==1?10:15;
        wrist_left=(w-4)/2;
        for(integer row=0;row<32;row=row+1) begin
            for(integer col=0;col<32;col=col+1) begin
                px=col-start_x-bend*((31-row)/2);
                py=row-start_y;
                if((!disconnected || row!=31) && px>=0 && py>=0)
                    pose_mask[row*32+col]=
                        (kind==1 && px<10 && py<10) ||
                        (kind!=1 && ((px<w && py>=7 && py<15) ||
                            (px<(kind==2?14:(kind==3?5:8)) && px%3<2 && py<7))) ||
                        (py>=palm_height && px>=wrist_left && px<wrist_left+4);
            end
        end
        @(negedge clk);
        gesture_clear=0;pose_start=1;
        @(negedge clk);
        pose_start=0;
        wait(pose_done);
        @(negedge clk);
        if(wrist_shape!==expected || (disconnected && wrist_found))
            $fatal(1,"Wrist pose %0d angle %0d, expected %0d got %0d",kind,bend,expected,wrist_shape);
    endtask
    task screenshot_pose(input [255:0] rows,input [1:0] expected);
        reg [15:0] row_bits;
        @(negedge clk);gesture_clear=1;
        for(integer y=0;y<32;y++) begin
            row_bits=rows[255-(y/2)*16 -: 16];
            for(integer x=0;x<32;x++) pose_mask[y*32+x]=row_bits[x/2];
        end
        @(negedge clk);gesture_clear=0;pose_start=1;
        @(negedge clk);pose_start=0;
        wait(pose_done);
        @(negedge clk);
        if(!wrist_found || wrist_shape!==expected)
            $fatal(1,"Screenshot mask expected shape %d, got %d",expected,wrist_shape);
    endtask
    task swipe_sample(input bit present,input [4:0] cx,cy,input [3:0] edges,
        input [2:0] expected,input [1:0] remnant=0);
        @(negedge clk);
        swipe_hand=present;swipe_empty=!present && remnant==0;swipe_fragment=remnant;
        swipe_x=cx;swipe_y=cy;swipe_edges=edges;
        swipe_tick=1;
        @(negedge clk);
        swipe_tick=0;
        if(swipe_direction!==expected)
            $fatal(1,"Swipe stage %0d expected %0d got %0d",swipe_stage,expected,swipe_direction);
    endtask
    task gesture_boundary;
        @(negedge clk);gesture_pv=0;gesture_fs=1;
        @(negedge clk);gesture_fs=0;
    endtask
    task gesture_frame(input integer kind,left);
        integer gx,gy;
        bit on;
        for(integer row=112;row<368;row=row+2) begin
            for(integer col=192;col<448;col=col+2) begin
                @(negedge clk);
                gx=(row-112)/8-left;gy=31-(col-192)/8;
                on=kind==1 && gx>=0 && gx<10 && gy>=12 && gy<22;
                if(kind==2 && gx>=0) on=(gx<8 && gy>=16 && gy<24) ||
                    (gx<5 && gx%3<2 && gy>=9 && gy<16) || (gx>=2 && gx<6 && gy>=24);
                if(kind==3) on=gx>=29 && gx<32 && gy>=16 && gy<20;
                gesture_x=col;gesture_y=row;gesture_pv=1;
                gesture_pixel=on?16'hffff:16'h0000;
            end
        end
        @(negedge clk);gesture_pv=0;
        repeat(9000) @(negedge clk);
        sampled_anchor=gesture_anchor;
        gesture_boundary();
    endtask

    task check_button(input [5:0] key,input [2:0] expected);
        integer before_press;
        before_press=button_count;
        keys_pressed=key;repeat(11) @(negedge clk);
        if(button_count!=before_press+1 || last_button_command!=expected)
            $fatal(1,"Button %06b did not issue command %0d exactly once while held",key,expected);
        keys_pressed=0;repeat(5) @(negedge clk);
        if(button_count!=before_press+1) $fatal(1,"Button release duplicated the command");
    endtask

    integer held_phase;
    bit display_done=0,scan_done=0,bank_done=0,gesture_done=0,pipeline_done=0,button_done=0;
    initial begin
        repeat(3) @(negedge clk);
        button_rst=0;
        check_button(6'b000001,1);
        check_button(6'b000010,2);
        check_button(6'b000100,3);
        check_button(6'b001000,5);
        check_button(6'b010000,6);
        check_button(6'b100000,4);
        keys_pressed=6'b001001;repeat(5) @(negedge clk);
        keys_pressed=6'b001000;repeat(5) @(negedge clk);
        keys_pressed=0;repeat(5) @(negedge clk);
        if(button_count!=6) $fatal(1,"Multiple buttons selected a filter");
        buttons_enabled=0;keys_pressed=6'b010000;repeat(5) @(negedge clk);
        buttons_enabled=1;repeat(5) @(negedge clk);
        keys_pressed=0;repeat(5) @(negedge clk);
        if(button_count!=6) $fatal(1,"A button held during mode entry selected a filter");
        button_done=1;
    end
    initial begin
        for(integer bend=-1;bend<=1;bend=bend+1) begin
            pose_case(2,bend,0,2);
            pose_case(3,bend,0,3);
        end
        pose_case(1,0,0,1);
        pose_case(4,0,0,0);
        pose_case(3,0,1,0);
        // 16x16 masks from the screenshots, expanded to 32x32.
        screenshot_pose(256'h0000000000000000000000000f000f801fc01fc00fc00fc00fc00fc00fc00f80,1);
        screenshot_pose(256'h0000000000000880198009800f000f000f800f800f800f801f801f801f001f00,3);
        screenshot_pose(256'h0000000009000d000d000f400fc0cf906ff07fc03f801f801f001f001e001e00,2);
        swipe_sample(0,0,0,0,0);swipe_sample(0,0,0,0,0);
        swipe_sample(1,3,14,1,0);swipe_sample(1,15,15,0,0);swipe_sample(1,28,16,2,0);
        swipe_sample(0,0,0,0,0);swipe_sample(0,0,0,0,3);
        repeat(5) begin
            @(negedge clk);swipe_tick=1;
            @(negedge clk);swipe_tick=0;
        end
        swipe_sample(1,28,17,2,0);swipe_sample(1,16,17,0,0);swipe_sample(1,3,15,1,0);
        swipe_sample(0,0,0,0,0);swipe_sample(0,0,0,0,2);
        repeat(5) begin
            @(negedge clk);swipe_tick=1;
            @(negedge clk);swipe_tick=0;
        end
        // Reject a diagonal, a disappearance from the center, and a bounce.
        swipe_sample(1,3,7,1,0);swipe_sample(1,15,17,0,0);swipe_sample(1,28,22,2,0);
        swipe_sample(0,0,0,0,0);swipe_sample(0,0,0,0,0);
        swipe_sample(1,3,16,1,0);swipe_sample(1,15,16,0,0);
        swipe_sample(0,0,0,0,0);swipe_sample(0,0,0,0,0);swipe_sample(0,0,0,0,0);
        swipe_sample(1,3,16,1,0);swipe_sample(1,15,16,0,0);swipe_sample(1,4,16,1,0);
        if(swipe_reason!=4) $fatal(1,"Reversal reason missing");
        swipe_sample(0,0,0,0,0);swipe_sample(0,0,0,0,0);
        // Center skipped between frames, with short-lived exit remnants.
        swipe_sample(1,6,15,0,0);swipe_sample(1,25,17,0,0);
        if(swipe_stage!=4) $fatal(1,"Fast swipe did not bridge the sampled center");
        swipe_sample(0,0,0,0,0,2);swipe_sample(0,0,0,0,0,2);
        swipe_sample(0,0,0,0,0);swipe_sample(0,0,0,0,3);
        gesture_done=1;
    end
    initial begin
        repeat(3) @(negedge clk);
        gesture_rst=0;gesture_command=1;
        @(negedge clk);gesture_command=0;
        gesture_boundary();
        repeat(8) gesture_frame(0,0);
        if(!gesture_report[21]) $fatal(1,"Gesture pipeline did not calibrate background");
        repeat(3) gesture_frame(2,8);
        if(!gesture_report[24] || gesture_report[15:14]!=3)
            $fatal(1,"Camera ROI did not publish the wrist-anchored scissors result");
        if(!sampled_anchor[10]) $fatal(1,"Stable foreground top did not produce an AR anchor");
        repeat(2) gesture_frame(0,0);
        gesture_frame(1,-5);gesture_frame(1,25);
        if(!gesture_report[20] || gesture_report[13:11]!=0) $fatal(1,"Early swipe publication");
        gesture_frame(3,0);
        if(!gesture_report[20] || gesture_report[13:11]!=0) $fatal(1,"Exit fragment lost the camera track");
        gesture_frame(0,0);
        if(gesture_report[13:11]!=0) $fatal(1,"One empty frame finished a swipe");
        gesture_frame(0,0);
        if(gesture_report[13:11]!=3) $fatal(1,"Swipe did not reach the camera report");
        pipeline_done=1;
    end
    initial begin
        repeat(3) @(negedge clk);
        rst=0;
        ui_mode=1;tick(0);
        analysis[13:11]=3;tick(0);
        if(!activity || display.reaction_direction!=3) $fatal(1,"Completed swipe did not animate Usagi");
        x=654;y=267;repeat(4) @(negedge clk);
        if(display.game_pose!=6 || display.sprite_dd!==24'hf8e6a0)
            $fatal(1,"Head pat did not display the raised paw");
        repeat(15) tick(0);
        if(!activity || display.reaction_pose) $fatal(1,"First swipe pose changed too early");
        tick(0);
        if(!activity || !display.reaction_pose) $fatal(1,"Swipe pose did not change on LCD frame 16");
        if(display.game_pose!=7 || display.sprite_dd!==24'h0)
            $fatal(1,"Head pat did not move the paw toward the temple");
        repeat(111) tick(0);
        if(!activity) $fatal(1,"Swipe animation ended before LCD frame 128");
        tick(0);
        if(activity) $fatal(1,"Swipe animation exceeded 128 LCD frames");
        repeat(5) tick(0);
        if(activity) $fatal(1,"Held swipe direction retriggered the same reaction");
        analysis[13:11]=0;tick(0);
        analysis[13:11]=2;tick(0);
        x=493;y=285;repeat(4) @(negedge clk);
        if(display.game_pose!=4 || display.sprite_dd!==24'hf8e6a0)
            $fatal(1,"Wave did not display the outward paw");
        repeat(16) tick(0);
        if(display.game_pose!=5 || display.sprite_dd!==24'h0)
            $fatal(1,"Wave did not swing the paw back in");
        repeat(112) tick(0);
        analysis[13:11]=0;
        analysis[21]=1;
        for(integer shape=1;shape<=3;shape=shape+1) begin
            analysis[22]=0;tick(0);tick(0);
            analysis[22]=1;analysis[15:14]=shape;tick(0);
            if(display.player!==shape[1:0] || display.opponent!==(shape==3?2'd1:shape[1:0]+2'd1))
                $fatal(1,"Incorrect winning hand for shape %0d",shape);
            x=628;y=283;repeat(4) @(negedge clk);
            if(display.sprite_dd!==(shape==1?24'he5c978:(shape==2?24'hf8e6a0:24'h0)))
                $fatal(1,"Integrated sprite switched to the wrong winning pose");
        end
        analysis[15:14]=1;analysis[13:11]=3;
        repeat(65) tick(0);
        if(display.player!=3 || display.reaction_direction!=0)
            $fatal(1,"Movement or a changed pose took priority over the active round");
        analysis[22]=0;tick(0);
        repeat(5) tick(0,0);
        if(display.player!=3) $fatal(1,"One missing camera frame released the round");
        tick(0);
        if(display.player!=0) $fatal(1,"Two empty camera frames did not release the round");
        tick(4);
        if(display.opponent!=0 || display.background_ready) $fatal(1,"Background command kept stale game state");
        analysis[21]=0;tick(0);
        ui_mode=2;tick(0);
        tick(1);
        if(!ar_view || hold_preview) $fatal(1,"Photo taken before a surface was found");
        display_surface=5;tick(1);
        if(hold_preview) $fatal(1,"AR capture started before background registration");
        analysis[21]=1;
        x=0;y=0;
        tick(1);
        if(!hold_preview || !display.copying) $fatal(1,"AR did not hold a source frame for the copy");
        held_phase=display.photo_phase;
        for(integer row=80;row<400;row=row+2) begin
            for(integer col=64;col<304;col=col+4) begin
                @(negedge clk);x=col;y=row;
                @(negedge clk);x=col+1;
            end
        end
        repeat(5) @(negedge clk);
        if(!display.picture_valid) $fatal(1,"Complete photo did not reach snapshot memory");
        x=0;y=0;tick(0);
        if(hold_preview || !display.photo_visible) $fatal(1,"Copy did not resume live preview");
        video_pair={16'h07e0,16'h07e0};
        x=64;y=80;repeat(4) @(negedge clk);
        if(rgb!==24'h00ff00) $fatal(1,"Live preview did not show unfiltered new frame");
        x=498;y=80;repeat(4) @(negedge clk);
        if(rgb!==24'h3f00c0) $fatal(1,"Warm photo lane did not retain the original blue pixel");
        x=496;tick(5);
        if(display.photo_filter!=4 || rgb!==24'h008000)
            $fatal(1,"D did not select green correction in the saved photo");
        tick(6);
        if(display.photo_filter!=5 || rgb!==24'h00ff00 || display.photo_phase!=held_phase)
            $fatal(1,"E did not restore the same unfiltered saved photo");
        x=64;repeat(4) @(negedge clk);
        if(rgb!==24'h00ff00) $fatal(1,"Green filter spilled into the live preview");
        x=498;
        tick(3);
        if(display.photo_phase!=held_phase || rgb!==24'h3f3f3f)
            $fatal(1,"Re-filtering changed the protected pose or image");
        tick(3);
        if(hold_preview || display.photo_filter!=0) $fatal(1,"Same key did not return to live video");
        valid=1;tick(2);ui_mode=0;tick(0);
        if(ar_view || hold_preview) $fatal(1,"Leaving AR did not release the photo");
        display_done=1;
    end
    initial begin
        repeat(3) @(negedge clk);
        scan_rst=0;
        scan_frame(0,1,0);
        scan_frame(1,1,0);
        scan_frame(1,1,0);
        scan_frame(1,0,0);
        scan_frame(1,1,0);
        scan_frame(1,1,0);
        scan_frame(1,1,5);
        scan_frame(0,1,0);
        scan_done=1;
    end
    initial begin
        repeat(8) @(negedge pclk);
        bank_rst=0;
        camera_frame(16'hf800,16'h001f);
        repeat(8) camera_cycle(0,0,1);
        if(!bank_inside || bank_pair!==32'h001ff800 || bank_odd || bank_pixel!==16'hf800)
            $fatal(1,"Parallel bank did not deliver both adjacent captured pixels");
        @(negedge clk);
        bank_x=66;bank_hold=1;
        camera_frame(16'hffff,16'h07e0);
        camera_frame(16'hffff,16'h07e0);
        repeat(8) camera_cycle(0,0,1);
        if(!bank_inside || bank_pair!==32'h001ff800 || !bank_odd || bank_pixel!==16'h001f)
            $fatal(1,"A new camera frame overwrote the held photo");
        bank_hold=0;
        repeat(12) @(negedge clk);
        if(bank_pair!==32'h07e0ffff || bank_pixel!==16'h07e0)
            $fatal(1,"Releasing the photo did not restore camera frames");
        bank_done=1;
    end
    initial begin
        wait(display_done && scan_done && bank_done && gesture_done && pipeline_done && button_done);
        $display("PASS final camera: poses, swipe recognition and timing, AR buttons and photo comparison");
        $finish;
    end
    initial begin #9000000;$fatal(1,"Final camera test timeout");end
endmodule
