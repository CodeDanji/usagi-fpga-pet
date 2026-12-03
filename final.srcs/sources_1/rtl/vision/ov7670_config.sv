// OV7670 VGA RGB565 configuration. Register meanings: OmniVision DS v1.01.
// Window and RGB matrix numeric values cross-checked against upstream Linux
// drivers/media/i2c/ov7670.c. Controller/state machine written for this project.
module ov7670_config #(
    parameter integer QUARTER_CYCLES=63,
    parameter integer RESET_CYCLES=250000,  // 10 ms at 25 MHz
    parameter integer SETTLE_CYCLES=7500000 // 300 ms after changes
)(
    input wire clk,rst,color_bars,awb_gain_enable,slow_pclk,lock_auto,
    input wire sda_in,
    output wire scl_low,sda_low,
    output wire reset_n,
    output reg ready,failed,auto_locked,
    output reg [15:0] sensor_id,
    output reg [3:0] error_code
);
    localparam HOLD=0,WAIT_RESET=1,ISSUE=2,WAIT_BUS=3,DELAY=4,FINISHED=5;
    localparam LOCK_WRITE=6,LOCK_WRITE_WAIT=7,LOCK_READ=8,LOCK_READ_WAIT=9,LOCK_SETTLE=10;
    localparam [7:0] COM8_AUTO=8'he7, COM8_LOCKED=COM8_AUTO & 8'hf8;
    localparam [7:0] COM16_BASE=8'h10, COM16_AWB_GAIN=8'h08;
    localparam [5:0] READ_COM7=6'd32, READ_COM15=6'd33, READ_COM16=6'd34, READ_CLKRC=6'd35;
    reg [3:0] state;
    reg [23:0] delay_count;
    reg [5:0] index;
    reg bars_hold,awb_gain_hold,slow_hold,start,read;
    reg [7:0] address,value;
    wire busy,done,nack;
    wire [7:0] returned;
    sccb_master #(.QUARTER_CYCLES(QUARTER_CYCLES)) bus(
        .clk(clk),.rst(rst),.start(start),.read(read),.address(address),.write_data(value),
        .sda_in(sda_in),.scl_low(scl_low),.sda_low(sda_low),.busy(busy),
        .done(done),.nack(nack),.read_data(returned));
    assign reset_n=!rst && state!=HOLD;
    // First reset, identify, then explicit format/clock/window/automatic controls.
    // With PLL bypass, CLKRC divides the forwarded 25 MHz by 2 or 4.
    wire [7:0] com16_value=COM16_BASE | (awb_gain_hold?COM16_AWB_GAIN:8'h00);
    wire [7:0] clkrc_value=slow_hold ? 8'h03 : 8'h01;
    function automatic [15:0] setting(input [5:0] i,input bit bars,input [7:0] com16,clkrc);
        case(i)
            0:setting=16'h1280;
            1:setting=16'h0a00; 2:setting=16'h0b00;
            3:setting=16'h1204; 4:setting={8'h11,clkrc}; 5:setting=16'h6b0a;
            6:setting=16'h0c00; 7:setting=16'h3e00; 8:setting=16'h1500;
            9:setting=16'h1713;10:setting=16'h1801;11:setting=16'h32b6;
            12:setting=16'h1902;13:setting=16'h1a7a;14:setting=16'h030a;
            15:setting=16'h8c00;16:setting=16'h0400;17:setting=16'h40d0;
            18:setting=16'h1438;19:setting=16'h4fb3;20:setting=16'h50b3;
            21:setting=16'h5100;22:setting=16'h523d;23:setting=16'h53a7;
            24:setting=16'h54e4;25:setting=16'h589e;
            26:setting=16'h3dc0;27:setting={8'h13,COM8_AUTO};28:setting=16'h1e00;
            29:setting=16'hb084; // Reserved register initialized by the upstream Linux driver.
            30:setting={8'h42,bars?8'h08:8'h00};
            31:setting={8'h41,com16};
            READ_COM7:setting=16'h1200;
            READ_COM15:setting=16'h4000;
            READ_COM16:setting=16'h4100;
            READ_CLKRC:setting=16'h1100;
            default:setting=0;
        endcase
    endfunction
    wire [15:0] entry=setting(index,bars_hold,com16_value,clkrc_value);
    always @(posedge clk) begin
        start<=0;
        if(rst) begin
            state<=HOLD;delay_count<=0;index<=0;bars_hold<=color_bars;
            awb_gain_hold<=awb_gain_enable;slow_hold<=slow_pclk;
            ready<=0;failed<=0;sensor_id<=0;error_code<=0;
            auto_locked<=0;
            start<=0;read<=0;address<=0;value<=0;
        end else if(state==FINISHED &&
            (bars_hold!=color_bars || awb_gain_hold!=awb_gain_enable || slow_hold!=slow_pclk)) begin
            state<=HOLD;delay_count<=0;ready<=0;failed<=0;index<=0;bars_hold<=color_bars;
            awb_gain_hold<=awb_gain_enable;slow_hold<=slow_pclk;
            error_code<=0;
            auto_locked<=0;
        end else case(state)
            HOLD: if(delay_count==RESET_CYCLES-1) begin delay_count<=0;state<=WAIT_RESET;end
                  else delay_count<=delay_count+1'b1;
            WAIT_RESET: if(delay_count==RESET_CYCLES-1) begin delay_count<=0;state<=ISSUE;end
                        else delay_count<=delay_count+1'b1;
            ISSUE: if(!busy) begin
                address<=entry[15:8];value<=entry[7:0];
                read<=(index==1 || index==2 || index>=READ_COM7);start<=1;state<=WAIT_BUS;
            end
            WAIT_BUS: if(done) begin
                if(index==1) sensor_id[15:8]<=returned;
                if(index==2) sensor_id[7:0]<=returned;
                if(nack || (index==1 && returned!=8'h76) || (index==2 && returned!=8'h73) ||
                   (index==READ_COM7 && returned!=8'h04) || (index==READ_COM15 && returned!=8'hd0) ||
                   (index==READ_COM16 && returned[3]!=awb_gain_hold) ||
                   (index==READ_CLKRC && returned[6:0]!=clkrc_value[6:0])) begin
                    failed<=1;ready<=0;state<=FINISHED;
                    error_code<=nack?1:(index<3?2:3);
                end else if(index==0) begin index<=1;delay_count<=0;state<=WAIT_RESET;end
                else if(index==READ_CLKRC) begin delay_count<=0;state<=DELAY;end
                else begin index<=index+1'b1;state<=ISSUE;end
            end
            DELAY: if(delay_count==SETTLE_CYCLES-1) begin ready<=1;state<=FINISHED;end
                   else delay_count<=delay_count+1'b1;
            FINISHED: if(ready && !failed && !bars_hold && lock_auto && !auto_locked)
                state<=LOCK_WRITE;
            LOCK_WRITE: if(!busy) begin
                address<=8'h13;value<=COM8_LOCKED;read<=0;start<=1;state<=LOCK_WRITE_WAIT;
            end
            LOCK_WRITE_WAIT: if(done) begin
                if(nack) begin failed<=1;error_code<=4;state<=FINISHED;end
                else state<=LOCK_READ;
            end
            LOCK_READ: if(!busy) begin
                address<=8'h13;read<=1;start<=1;state<=LOCK_READ_WAIT;
            end
            LOCK_READ_WAIT: if(done) begin
                if(nack || returned[2:0]!=3'b000) begin failed<=1;error_code<=4;state<=FINISHED;end
                else begin delay_count<=0;state<=LOCK_SETTLE;end
            end
            // Keep the live stream running while the sensor applies the new setting.
            LOCK_SETTLE: if(delay_count==SETTLE_CYCLES-1) begin auto_locked<=1;state<=FINISHED;end
                         else delay_count<=delay_count+1'b1;
            default: begin end
        endcase
    end
endmodule
