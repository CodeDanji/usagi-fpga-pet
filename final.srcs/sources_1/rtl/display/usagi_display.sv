module usagi_display #(
    parameter SPRITE_FILE="usagi_128x128.mem",
    parameter integer SPRITE_X=272,SPRITE_Y=80,SCALE=2
)(
    input wire clk,rst, input wire [11:0] x,y,
    input wire de_in,hs_in,vs_in,
    input wire happy,live,good,
    input wire [19:0] yellow_count,
    input wire [15:0] frame_number,
    output reg [7:0] r,g,b, output reg de,hs,vs
);
    wire inside_sprite=x>=SPRITE_X && x<SPRITE_X+128*SCALE &&
                       y>=SPRITE_Y && y<SPRITE_Y+128*SCALE;
    wire [6:0] sx=(x-SPRITE_X)/SCALE,sy=(y-SPRITE_Y)/SCALE;
    wire sprite_opaque;
    wire [23:0] palette;
    usagi_sprite #(.SPRITE_FILE(SPRITE_FILE)) art(.clk(clk),.happy(happy),.round_shape(2'd0),
        .x(sx),.y(sy),.opaque(sprite_opaque),.rgb(palette));
    reg sprite_d,de_d,hs_d,vs_d;
    reg [23:0] bg_d;
    reg [23:0] bg;
    integer bit_index;
    always @* begin
        bg=24'h182334;
        if(x<4 || x>=796 || y<4 || y>=476) bg=24'h52627a;
        // Top status: live stream / complete ROI / detected card.
        if(y>=20 && y<44) begin
            if(x>=24 && x<104) bg=live?24'h36c878:24'hcc4050;
            if(x>=120 && x<200) bg=good?24'h36c878:24'hcc4050;
            if(x>=216 && x<296) bg=happy?24'hffda30:24'h52627a;
        end
        // Raw yellow count bar, 32 pixels per unit of horizontal extent.
        if(y>=360 && y<380 && x>=80 && x<720)
            bg=((x-80)*32<yellow_count)?24'hffda30:24'h344359;
        // Binary frame number; LSB on left. Useful without a text renderer.
        bit_index=(x-80)/24;
        if(y>=408 && y<424 && x>=80 && x<464)
            bg=frame_number[bit_index]?24'h76baff:24'h344359;
    end
    always @(posedge clk) begin
        if(rst) begin
            sprite_d<=0;de_d<=0;hs_d<=1;vs_d<=1;bg_d<=0;
            r<=0;g<=0;b<=0;de<=0;hs<=1;vs<=1;
        end else begin
            sprite_d<=inside_sprite;
            bg_d<=bg;de_d<=de_in;hs_d<=hs_in;vs_d<=vs_in;
            {r,g,b}<=de_d?((sprite_d && sprite_opaque)?palette:bg_d):24'h0;
            de<=de_d;hs<=hs_d;vs<=vs_d;
        end
    end
endmodule

module usagi_sprite #(
    parameter SPRITE_FILE="usagi_128x128.mem",
    parameter bit ROUND_SPRITES=0
)(
    input wire clk,happy,
    input wire [6:0] x,y,
    input wire [1:0] round_shape,
    output wire opaque,
    output reg [23:0] rgb
);
    // Two transparent 128x128 frames, with a synchronous BRAM read.
    (* rom_style="block" *) reg [3:0] sprite[0:32767];
    reg [3:0] base_index;
    wire [3:0] index;
    initial $readmemh(SPRITE_FILE,sprite);
    always @(posedge clk) base_index<=sprite[{happy,y,x}];
    generate if(ROUND_SPRITES) begin: round_art
        // The full-body frames include the arm and its join at the shoulder.
        (* rom_style="block" *) reg [3:0] poses[0:49151];
        reg [3:0] pose_index;
        reg use_pose;
        wire [1:0] frame=round_shape==0?2'd0:round_shape-1'b1;
        initial $readmemh("usagi_round_128x128.mem",poses);
        always @(posedge clk) begin
            pose_index<=poses[{frame,y,x}];
            use_pose<=round_shape!=0;
        end
        assign index=use_pose?pose_index:base_index;
    end else begin: base_art
        assign index=base_index;
    end endgenerate
    assign opaque=index!=0;
    always @* begin
        case(index)
            1:rgb=24'hf8e6a0;
            2:rgb=24'h302c27;
            3:rgb=24'hf2a6ac;
            4:rgb=24'hfff7d5;
            5:rgb=24'he5c978;
            6:rgb=24'hb59d66;
            7:rgb=24'hf2acb0;
            8:rgb=24'he99aa5;
            9:rgb=24'hfffff7;
            10:rgb=24'hf3d88f;
            11:rgb=24'he0a8a0;
            12:rgb=24'h6e5f45;
            13:rgb=24'hd0be86;
            14:rgb=24'hf9ccbc;
            15:rgb=24'hfceeb7;
            default:rgb=0;
        endcase
    end
endmodule
