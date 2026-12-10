// Synthesizable 5x7 text panel. Coordinates are delayed by the caller.
module vision_diagnostics_display #(parameter bit FINAL_MODES=0)(
    input wire [11:0] x,y,input wire enabled,valid,
    input wire [40:0] analysis,
    input wire [1:0] mode,player,opponent,
    input wire [2:0] photo_filter,
    input wire surface_found,game_bg,
    input wire [2:0] reaction_direction,
    output reg mask,output reg [23:0] rgb
);
    wire [3:0] color_id=analysis[3:0];wire [6:0] percent=analysis[10:4];
    wire [2:0] direction=analysis[13:11];wire [1:0] object_id=analysis[15:14];
    wire background_ready=analysis[21],target=analysis[22],exiting=analysis[23];
    wire [3:0] runs=analysis[29:26];wire [10:0] area=analysis[40:30];
    function automatic [79:0] color_name(input [3:0] id);
        case(id)
            4'd0:color_name="UNKNOWN   ";
            4'd1:color_name="BLACK     ";
            4'd2:color_name="WHITE     ";
            4'd3:color_name="GRAY      ";
            4'd4:color_name="RED       ";
            4'd5:color_name="ORANGE    ";
            4'd6:color_name="YELLOW    ";
            4'd7:color_name="GREEN     ";
            4'd8:color_name="CYAN      ";
            4'd9:color_name="BLUE      ";
            4'd10:color_name="MAGENTA   ";
            default:color_name="UNKNOWN   ";
        endcase
    endfunction
    function automatic [79:0] shape_name(input [1:0] id);
        case(id)
            1:shape_name="ROCK      ";
            2:shape_name="PAPER     ";
            3:shape_name="SCISSORS  ";
            default:shape_name="UNKNOWN   ";
        endcase
    endfunction
    function automatic [95:0] move_name(input [2:0] id);
        case(id)
            3'd2:move_name="LEFT        ";
            3'd3:move_name="RIGHT       ";
            default:move_name="            ";
        endcase
    endfunction
    function automatic [34:0] glyph(input [7:0] ch);
        case(ch)
            8'd48:glyph=35'b01110100011001110101110011000101110;
            8'd49:glyph=35'b00100011000010000100001000010001110;
            8'd50:glyph=35'b01110100010000100010001000100011111;
            8'd51:glyph=35'b11110000010000101110000010000111110;
            8'd52:glyph=35'b00010001100101010010111110001000010;
            8'd53:glyph=35'b11111100001000011110000010000111110;
            8'd54:glyph=35'b01110100001000011110100011000101110;
            8'd55:glyph=35'b11111000010001000100010000100001000;
            8'd56:glyph=35'b01110100011000101110100011000101110;
            8'd57:glyph=35'b01110100011000101111000010000101110;
            8'd65:glyph=35'b01110100011000111111100011000110001;
            8'd66:glyph=35'b11110100011000111110100011000111110;
            8'd67:glyph=35'b01111100001000010000100001000001111;
            8'd68:glyph=35'b11110100011000110001100011000111110;
            8'd69:glyph=35'b11111100001000011110100001000011111;
            8'd70:glyph=35'b11111100001000011110100001000010000;
            8'd71:glyph=35'b01111100001000010111100011000101111;
            8'd72:glyph=35'b10001100011000111111100011000110001;
            8'd73:glyph=35'b11111001000010000100001000010011111;
            8'd74:glyph=35'b00111000100001000010100101001001100;
            8'd75:glyph=35'b10001100101010011000101001001010001;
            8'd76:glyph=35'b10000100001000010000100001000011111;
            8'd77:glyph=35'b10001110111010110101100011000110001;
            8'd78:glyph=35'b10001110011010110011100011000110001;
            8'd79:glyph=35'b01110100011000110001100011000101110;
            8'd80:glyph=35'b11110100011000111110100001000010000;
            8'd81:glyph=35'b01110100011000110001101011001001101;
            8'd82:glyph=35'b11110100011000111110101001001010001;
            8'd83:glyph=35'b01111100001000001110000010000111110;
            8'd84:glyph=35'b11111001000010000100001000010000100;
            8'd85:glyph=35'b10001100011000110001100011000101110;
            8'd86:glyph=35'b10001100011000110001100010101000100;
            8'd87:glyph=35'b10001100011000110101101011010101010;
            8'd88:glyph=35'b10001100010101000100010101000110001;
            8'd89:glyph=35'b10001100010101000100001000010000100;
            8'd90:glyph=35'b11111000010001000100010001000011111;
            8'd58:glyph=35'b00000001000010000000001000010000000;
            8'd47:glyph=35'b00001000100001000100010000100010000;
            8'd45:glyph=35'b00000000000000011111000000000000000;
            8'd37:glyph=35'b11001110100010000100010001011000110;
            default:glyph=0;
        endcase
    endfunction
    function automatic [7:0] digit(input [10:0] value,input integer place);
        case(place)
            3:digit=8'd48+value/1000;
            0:digit=8'd48+(value/100)%10;
            1:digit=8'd48+(value/10)%10;
            default:digit=8'd48+value%10;
        endcase
    endfunction
    reg [255:0] line;
    reg [79:0] shape_label;
    reg [95:0] move_label;
    reg [7:0] ch;reg [34:0] bits;
    integer row,col,fx,fy;
    wire ar_view=FINAL_MODES && mode==2;
    wire game=FINAL_MODES && mode==1;
    wire [11:0] text_x=x-(ar_view?12'd316:12'd392);
    wire [7:0] text_y=y-72;
    reg [255:0] swipe_label;
    always @* begin
        case(analysis[18:16])
            1:swipe_label="SWIPE READY                     ";
            2:swipe_label="SWIPE ENTERED                   ";
            3:swipe_label="SWIPE CENTER                    ";
            4:swipe_label="SWIPE OPPOSITE EDGE             ";
            5:swipe_label="SWIPE CHECKING EXIT             ";
            default:begin
                case(analysis[2:0])
                    1:swipe_label="SWIPE WAIT FOR BG OR VIDEO      ";
                    2:swipe_label="SWIPE START AT EDGE             ";
                    3:swipe_label="SWIPE LOST HAND                 ";
                    4:swipe_label="SWIPE REVERSED                  ";
                    5:swipe_label="SWIPE TOO STEEP                 ";
                    6:swipe_label="SWIPE TIMEOUT                   ";
                    7:swipe_label="SWIPE EXIT LOST                 ";
                    default:swipe_label="SWIPE WAITING FOR EMPTY         ";
                endcase
            end
        endcase
        row=text_y/24;col=text_x/12;fx=(text_x%12)/2;fy=(text_y%24)/2;
        shape_label=shape_name(object_id);move_label=move_name(direction);
        if(!valid) begin shape_label="NO VIDEO  ";move_label="NO VIDEO    ";end
        else if(!background_ready) begin shape_label="NEED BG   ";move_label="NEED BG     ";end
        else if(!target && !exiting) move_label="NO TARGET   ";
        else if(!target) shape_label="NO TARGET ";
        line="                                ";
        case(row)
            0:line="VISION TEST  - IMAGE AXES       ";
            1:line={"COLOR: ",color_name(valid?color_id:4'd0)," ",digit({4'b0,percent},0),digit({4'b0,percent},1),digit({4'b0,percent},2),"%          "};
            2:line={(valid && exiting)?"EXIT: ":"MOVE: ",move_label,"              "};
            3:line={"SHAPE: ",shape_label,"               "};
            4:line={"FINGER RUNS: ",digit({7'd0,runs},0),digit({7'd0,runs},2),"                 "};
            5:line={"AREA: ",digit(area,3),digit(area,0),digit(area,1),digit(area,2)," / 1024               "};
            7:line="EMPTY SQUARE THEN PRESS C       ";
            8:line="KEEP PALM AND FINGERS IN SQUARE ";
            9:line="DIP2 SHOWS THE HAND MASK        ";
        endcase
        if(FINAL_MODES) begin
            if(ar_view) begin
                case(row)
                    0:line="AR DANCE                        ";
                    1:begin
                        case(photo_filter)
                            1:line="PHOTO WARM                      ";
                            2:line="PHOTO COOL                      ";
                            3:line="PHOTO MONO                      ";
                            4:line="GREEN FIX                       ";
                            5:line="PHOTO ORIGINAL                  ";
                            default:line=surface_found?"SURFACE LOCK                    ":
                                (!valid?"NO VIDEO                        ":
                                (!game_bg?"F FOR BG                        ":"FINDING PLACE                   "));
                        endcase
                    end
                    3:line="A WARM                          ";
                    4:line="B COOL                          ";
                    5:line="C MONO                          ";
                    6:line="D GREEN                         ";
                    7:line="E ORIGINAL                      ";
                    8:line=photo_filter!=0?"REPEAT CLOSE                    ":"F EMPTY BG                      ";
                    default:line="                                ";
                endcase
            end else if(game) begin
                case(row)
                    0:line="ROCK PAPER SCISSORS             ";
                    1:line=player!=0?{"YOU: ",shape_name(player),"                 "}:
                        (!valid?"WAIT FOR CAMERA                 ":
                        (!game_bg?"EMPTY SQUARE THEN PRESS C       ":"WRIST AT BOTTOM FOR HAND SIGN  "));
                    2:line=opponent!=0?{"USAGI: ",shape_name(opponent),"               "}:
                        (game_bg?swipe_label:"                                ");
                    3:line=opponent!=0?"USAGI WINS / REMOVE HAND        ":
                        (reaction_direction==2?"USAGI WAVES                     ":
                        (reaction_direction==3?"USAGI PATS ITS HEAD             ":"                                "));
                    default:line="                                ";
                endcase
            end else begin
                case(row)
                    0:line="CAMERA DEBUG                    ";
                    1:line="DIP5 SENSOR COLOR BARS          ";
                    6:line="A AWB GAIN / B-A PCLK           ";
                    8:line=analysis[24]?"WRIST LOCKED / FINGERS UP      ":"PUT WRIST AT BOTTOM EDGE       ";
                    10:line=swipe_label;
                    default:begin end
                endcase
            end
        end
        ch=32;bits=0;
        if(col>=0 && col<32) ch=line[255-col*8 -:8];
        bits=glyph(ch);
        mask=enabled && x>=(ar_view?312:376) && x<(ar_view?490:792) &&
            y>=64 && y<(game?176:344);
        rgb=24'h142032;
        if(mask && text_x<(ar_view?168:384) && fy<7 && fx<5 && row<=10)
            if(bits[34-fy*5-fx]) rgb=row==0?24'hffda30:24'he8f0ff;
    end
endmodule
