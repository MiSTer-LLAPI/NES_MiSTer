// SPDX-License-Identifier: GPL-3.0-or-later
// One complete LLAPI report -> the existing NES serial gamepad bit order.
// Raw controller contracts and target-specific bindings: llapi/CONTROLLER_PROFILES.md.
module nes_llapi_profile (
    input wire valid,
    input wire [7:0] controller_type,
    input wire [31:0] buttons,
    input wire [71:0] analog,
    output reg [7:0] mapped,
    output reg [7:0] owned,
    output reg osd,
    output wire gun,
    output wire paddle
);
    // Bits: A, B, Select, Start, Up, Down, Left, Right (first shifted bit is A).
    reg [3:0] direction; // Up, Down, Left, Right
    reg known_profile;
    wire [7:0] x = analog[7:0], y = analog[15:8];
    wire active = valid && controller_type != 8'd0 && controller_type != 8'hff;
    assign gun = active && controller_type == 8'd28;
    assign paddle = active && (controller_type == 8'd7 || controller_type == 8'd30 ||
                              controller_type == 8'd41 || controller_type == 8'd42);
    always_comb begin
        case (analog[71:64])
            8'd0: direction = 4'b1000;
            8'd1: direction = 4'b1001;
            8'd2: direction = 4'b0001;
            8'd3: direction = 4'b0101;
            8'd4: direction = 4'b0100;
            8'd5: direction = 4'b0110;
            8'd6: direction = 4'b0010;
            8'd7: direction = 4'b1010;
            default: direction = 4'd0;
        endcase
        // Preserve the native NES ID18 and legacy generic eight-button mapping.
        mapped = {buttons[24], buttons[25], buttons[26], buttons[27],
                  buttons[5], buttons[4], buttons[0], buttons[1]};
        owned = 8'hff;
        known_profile = 1'b0;
        if (controller_type == 8'd3 || controller_type == 8'd8)
            mapped[2] = buttons[6]; // Existing Saturn/legacy special Select.
        case (controller_type)
            8'd1, 8'd34, 8'd4, 8'd11, 8'd14, 8'd6, 8'd43, 8'd47: begin
                known_profile = 1'b1;
                mapped = {direction[0], direction[1], direction[2], direction[3],
                          2'b00, buttons[0], buttons[1]};
                owned = 8'hf3;
                case (controller_type)
                    8'd11: begin // Jaguar: A, B, Option, Pause.
                        mapped[3:0] = {buttons[5], buttons[4], buttons[1], buttons[7]};
                        owned = 8'hff;
                    end
                    8'd47: begin // SNES NTT Data gamepad subset, not Famicom NTT71.
                        mapped[3:2] = {buttons[5], buttons[4]};
                        owned = 8'hff;
                    end
                    8'd6, 8'd14: begin
                        mapped[7:4] = {x > 8'd200, x < 8'd50, y > 8'd200, y < 8'd50};
                        if (controller_type == 8'd6) begin
                            mapped[3] = buttons[4]; // 5200 Start; Pause is not Select.
                            owned = 8'hfb;
                        end
                    end
                    8'd43: begin // An Atari keypad owns no standard NES pad functions.
                        mapped = 8'd0;
                        owned = 8'd0;
                    end
                    default: begin end
                endcase
            end
            8'd28: begin // Zapper remains a separate $4017 peripheral.
                mapped = 8'd0;
                owned = 8'd0;
            end
            8'd7, 8'd30, 8'd41, 8'd42: begin
                mapped = {7'd0, buttons[0] | buttons[24]};
                owned = 8'h01;
            end
            default: begin end
        endcase
        // Never synthesize a physical OSD chord using complementary USB controls.
        osd = known_profile ? (mapped[5] && mapped[3] && mapped[1]) :
                              (buttons[26] && buttons[5] && buttons[0]);
        if (!active) begin
            mapped = 8'd0;
            owned = 8'd0;
            osd = 1'b0;
        end
    end
endmodule
