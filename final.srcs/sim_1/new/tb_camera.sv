`timescale 1ns/1ps
// Behavioral sensor speaks SCCB on real wires; DVP is independently generated.
module tb_camera;
    localparam W=640,H=480;
    reg core_clk=0,pclk=0,pixel_clk=0,rst=1,pclk_run=1;
    always #20 core_clk=~core_clk;
    always #15 pixel_clk=~pixel_clk;
    reg color_bars=0,awb_gain_enable=0,slow_pclk=0,lock_auto=0;
    tri1 sda;
    wire scl_low,sda_low,reset_n,ready,failed,auto_locked;
    wire scl=!scl_low;
    wire [15:0] sensor_id;wire [3:0] error_code;
    reg slave_low=0,absent=0,wrong_id=0;
    assign sda=sda_low?1'b0:1'bz;
    assign sda=slave_low?1'b0:1'bz;
    ov7670_config #(.QUARTER_CYCLES(8),.RESET_CYCLES(10),.SETTLE_CYCLES(20)) config_dut(
        .clk(core_clk),.rst(rst),.color_bars(color_bars),.awb_gain_enable(awb_gain_enable),
        .slow_pclk(slow_pclk),.lock_auto(lock_auto),.sda_in(sda),
        .scl_low(scl_low),.sda_low(sda_low),.reset_n(reset_n),.ready(ready),
        .failed(failed),.auto_locked(auto_locked),.sensor_id(sensor_id),.error_code(error_code));
    reg [7:0] registers[0:255];
    always begin
        #(registers[8'h11]==8'h03 ? 80 : 40);
        if(pclk_run) pclk=~pclk;
    end
    reg [7:0] slave_address,register_address,write_value;
    integer j,writes=0,color_setup_writes=0;
    task receive_byte(output reg [7:0] v);
        integer b;
        begin for(b=7;b>=0;b=b-1) begin @(posedge scl);v[b]=sda;end end
    endtask
    task acknowledge_byte;
        begin @(negedge scl);slave_low=!absent;@(posedge scl);@(negedge scl);slave_low=0;end
    endtask
    task wait_start;
        begin @(negedge sda);while(!scl) @(negedge sda);end
    endtask
    task wait_stop;
        begin @(posedge sda);while(!scl) @(posedge sda);end
    endtask
    task send_byte(input reg [7:0] v);
        integer b;
        begin
            for(b=7;b>=0;b=b-1) begin slave_low=!v[b];@(posedge scl);@(negedge scl);end
            slave_low=0;@(posedge scl);
            if(sda!==1'b1) $fatal(1,"SCCB read must end with master NACK");
            @(negedge scl);
        end
    endtask
    initial begin
        for(j=0;j<256;j=j+1) registers[j]=0;
        registers[8'h0a]=8'h76;registers[8'h0b]=8'h73;
        forever begin
            wait_start();receive_byte(slave_address);acknowledge_byte();
            if(slave_address==8'h42) begin
                receive_byte(register_address);acknowledge_byte();
                fork : write_or_stop
                    begin
                        receive_byte(write_value);acknowledge_byte();
                        if(!absent) begin
                            registers[register_address]=write_value;
                            writes=writes+1;
                            if(register_address==8'hb0 && write_value==8'h84)
                                color_setup_writes=color_setup_writes+1;
                        end
                        wait_stop();
                    end
                    wait_stop();
                join_any
                disable write_or_stop;
            end else if(slave_address==8'h43) begin
                send_byte(absent?8'hff:((wrong_id && register_address==8'h0a)?8'h00:registers[register_address]));
                wait_stop();
            end else $fatal(1,"Unexpected SCCB address %h",slave_address);
        end
    end
    reg [7:0] data=0;reg href=0,vsync=0;
    wire online,card,good;wire [19:0] yellow;wire [15:0] frames;
    wire motion,motion_ready;wire [12:0] motion_count;
    reg frame_tick=0,lcd_swap_enable=1;reg [11:0] lcd_x=64,lcd_y=40;
    wire [15:0] preview_pixel;wire preview_inside;
    camera_pipeline #(.WIDTH(W),.HEIGHT(H),.WATCHDOG_CYCLES(3000000)) path(
        .core_clk(core_clk),.core_rst(rst),.pclk(pclk),.cam_rst(rst),.configured(ready),
        .data(data),.href(href),.vsync(vsync),.online(online),.card(card),.good(good),
        .yellow(yellow),.frames(frames),.pixel_clk(pixel_clk),.pixel_rst(rst),
        .motion(motion),.motion_ready(motion_ready),.motion_count(motion_count),
        .command_valid(1'b0),.command(2'b00),.analysis(),
        .frame_tick(frame_tick),.lcd_x(lcd_x),.lcd_y(lcd_y),
        .preview_pixel(preview_pixel),.preview_inside(preview_inside));
    // Frequent LCD blanking boundaries allow ownership acknowledgements.
    integer lcd_cycle=0;
    always @(negedge pixel_clk) begin
        lcd_cycle=lcd_cycle+1;frame_tick=lcd_swap_enable && (lcd_cycle%100==0);
    end
    task cam_cycle(input reg [7:0] d,input reg h,input reg v);
        begin @(negedge pclk);data=d;href=h;vsync=v;end
    endtask
    function automatic [15:0] bar_color(input integer bar);
        case(bar)
            0:bar_color=16'hffff;
            1:bar_color=16'hffe0;
            2:bar_color=16'h07ff;
            3:bar_color=16'h07e0;
            4:bar_color=16'hf81f;
            5:bar_color=16'hf800;
            6:bar_color=16'h001f;
            default:bar_color=16'h0000;
        endcase
    endfunction
    task frame(input reg [15:0] color,input integer width,input bit bars=0);
        integer row,col;
        reg [15:0] rgb565;
        begin
            cam_cycle(0,0,1);repeat(4) cam_cycle(0,0,1);
            cam_cycle(0,0,0);
            for(row=0;row<H;row=row+1) begin
                for(col=0;col<width;col=col+1) begin
                    rgb565=bars?bar_color(col/(W/8)):color;
                    cam_cycle(rgb565[15:8],1,0);cam_cycle(rgb565[7:0],1,0);
                end
                repeat(4) cam_cycle(0,0,0);
            end
        end
    endtask
    task end_frame;
        begin cam_cycle(0,0,1);repeat(10) cam_cycle(0,0,1);#1000;end
    endtask
    initial begin
        #200;rst=0;
        wait(ready || failed);
        if(failed || sensor_id!=16'h7673 || writes<28 || registers[8'h40]!=8'hd0)
            $fatal(1,"Camera initialization/readback failed: id=%h error=%d writes=%d",sensor_id,error_code,writes);
        if(color_setup_writes!=1 || registers[8'hb0]!=8'h84)
            $fatal(1,"Expected sensor color setup write during initialization");
        if(registers[8'h41]!=8'h10) $fatal(1,"Expected baseline COM16 after initialization");
        if(registers[8'h11]!=8'h01) $fatal(1,"Expected 12.5 MHz PCLK after initialization");
        if(registers[8'h13]!=8'he7 || auto_locked) $fatal(1,"Expected automatic controls after initialization");
        @(negedge core_clk);lock_auto=1;
        wait(auto_locked || failed);
        if(failed || !ready || registers[8'h13]!=8'he0) $fatal(1,"Expected verified runtime lock without stopping video");
        @(negedge core_clk);lock_auto=0;
        frame(16'hffe0,W);frame(16'hffe0,W);frame(16'hffe0,W);end_frame();
        if(!online || !good || !card || yellow!=W*H/4) $fatal(1,"Real DVP yellow card not detected");
        if(!motion_ready || motion || motion_count!=0) $fatal(1,"Static image reported motion");
        #10000;
        if(!preview_inside || preview_pixel!=16'hffe0) $fatal(1,"Preview bank/byte order failed %h",preview_pixel);
        lcd_x=64+H/2-1;lcd_y=40+W/2-1;#1000;
        if(!preview_inside || preview_pixel!=16'hffe0) $fatal(1,"Preview last pixel address failed");
        frame(16'h001f,W);end_frame();
        if(!motion_ready || !motion || motion_count!=4800) $fatal(1,"Frame change not measured: %d",motion_count);
        frame(16'h001f,W);frame(16'h001f,W);end_frame();
        if(!motion_ready || motion || motion_count!=0) $fatal(1,"Motion did not settle on static image");
        if(card || !good) $fatal(1,"Blue control incorrectly detected");
        #10000;
        if(preview_pixel!=16'h001f) $fatal(1,"Preview did not switch to blue frame");
        lcd_swap_enable=0;
        frame(16'hffe0,W);frame(16'hffe0,W);frame(16'hffe0,W);end_frame();
        if(preview_pixel!=16'h001f) $fatal(1,"Writer overwrote the displayed preview bank");
        lcd_swap_enable=1;#10000;
        if(preview_pixel!=16'hffe0) $fatal(1,"Published preview bank did not switch in blanking");
        frame(16'hffe0,W-1);end_frame();
        if(good || card) $fatal(1,"Short frame accepted");
        if(motion_ready || motion) $fatal(1,"Bad frame accepted for motion");
        frame(16'hffe0,W);end_frame();pclk_run=0;#130000000;
        if(online || card || good) $fatal(1,"Stopped PCLK/frame watchdog did not clear state");
        if(motion || motion_ready) $fatal(1,"Stopped video retained motion");
        pclk_run=1;
        color_bars=1;slow_pclk=1;wait(!ready);wait(ready || failed);
        if(failed || registers[8'h42]!=8'h08 || auto_locked || registers[8'h13]!=8'he7)
            $fatal(1,"Sensor color-bar reconfiguration did not clear runtime lock");
        if(color_setup_writes!=2 || registers[8'hb0]!=8'h84)
            $fatal(1,"Expected sensor color setup write after color-bar reconfiguration");
        if(registers[8'h11]!=8'h03) $fatal(1,"Expected 6.25 MHz PCLK for color-bar capture");
        #1000;
        frame(0,W,1);frame(0,W,1);end_frame();
        if(!good) $fatal(1,"Color-bar DVP frame was rejected");
        lcd_x=184;
        for(integer bar=0;bar<8;bar=bar+1) begin
            lcd_y=40+(7-bar)*(W/16)+W/32;
            #1000;
            if(!preview_inside || preview_pixel!==bar_color(bar))
                $fatal(1,"RGB565 color-bar %d: expected %h, received %h",bar,bar_color(bar),preview_pixel);
        end
        @(negedge core_clk);slow_pclk=0;
        wait(!ready);wait(ready || failed);
        if(failed || registers[8'h11]!=8'h01 || registers[8'h42]!=8'h08)
            $fatal(1,"PCLK reconfiguration did not restore 12.5 MHz and preserve color bars");
        @(negedge core_clk);color_bars=0;
        wait(!ready);wait(ready || failed);
        if(failed || registers[8'h42]!=8'h00) $fatal(1,"Expected live video after color bars");
        @(negedge core_clk);awb_gain_enable=1;
        wait(!ready);wait(ready || failed);
        if(failed || registers[8'h41]!=8'h18 || registers[8'h42]!=8'h00)
            $fatal(1,"Camera AWB gain did not turn on in live mode");
        @(negedge core_clk);awb_gain_enable=0;
        wait(!ready);wait(ready || failed);
        if(failed || registers[8'h41]!=8'h10 || registers[8'h42]!=8'h00)
            $fatal(1,"Camera AWB gain did not return to baseline in live mode");
        wrong_id=1;color_bars=1;wait(!ready);wait(failed);
        if(error_code!=2) $fatal(1,"Wrong sensor ID accepted");
        absent=1;wrong_id=0;color_bars=0;wait(!failed);wait(failed);
        if(ready || error_code!=1) $fatal(1,"Missing camera was accepted");
        $display("PASS camera: SCCB writes/readback/NACK, ID rejection, missing sensor, VGA geometry, RGB565, card/control, preview ownership, watchdog, color bars");
        $finish;
    end
    initial begin #2000000000;$fatal(1,"Camera test timeout: config state=%d index=%d",config_dut.state,config_dut.index);end
endmodule
