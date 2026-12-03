// SPDX-License-Identifier: GPL-3.0-or-later
`timescale 1ns/1ps
module tb_nes_profiles;
    reg clk=0;
    always #10 clk=~clk;
    reg reset=1, valid0=0, valid1=0;
    reg [7:0] type0=0, type1=0;
    reg [31:0] buttons0=0, buttons1=0;
    reg [71:0] analog0=72'h0f8080808080808080, analog1=72'h0f8080808080808080;
    reg [127:0] status=0;
    reg [23:0] usb0=0, usb1=0, usb2=0, usb3=0;
    reg [7:0] paddle_usb[4];
    reg [2:0] strobe=0;
    reg [1:0] clock_pad=0;
    reg piano=0, raw_serial=0, mic=0, lightgun_en=0, trigger=0, light=0;
    reg [8:0] uart_data=9'h155;
    nes_mapping_harness dut (
        .clk(clk), .RESET(reset), .reset_nes(reset), .status(status),
        .joyA(usb0), .joyB(usb1), .joyC(usb2), .joyD(usb3), .pdl_usb(paddle_usb),
        .joypad_out(strobe), .joypad_clock(clock_pad), .piano(piano), .raw_serial(raw_serial),
        .mic(mic), .lightgun_en(lightgun_en), .trigger(trigger), .light(light), .uart_data(uart_data),
        .use_llapi(valid0), .use_llapi2(valid1), .llapi_type(type0), .llapi_type2(type1),
        .llapi_buttons(buttons0), .llapi_buttons2(buttons1), .llapi_analog(analog0), .llapi_analog2(analog1)
    );
    integer checks=0;
    task automatic check(input logic yes,input string label_text);
        checks++;
        if(yes !== 1'b1) $fatal(1,"%s type=%0d raw=%h A=%h B=%h usb=%h own=%h mapped=%h valid=%b",label_text,type0,buttons0,dut.nes_joy_A,dut.nes_joy_B,dut.joy_usb_0,dut.llapi_owned_a,dut.joy_ll_a,dut.llapi_profile1.active);
    endtask
    function automatic [23:0] usb(input [7:0] pad);
        usb={16'd0,pad[3:0],pad[4],pad[5],pad[6],pad[7]};
    endfunction
    function automatic [7:0] hat_expected(input integer h);
        case(h)
            0:hat_expected=8'h10; 1:hat_expected=8'h90; 2:hat_expected=8'h80;
            3:hat_expected=8'ha0; 4:hat_expected=8'h20; 5:hat_expected=8'h60;
            6:hat_expected=8'h40; 7:hat_expected=8'h50; default:hat_expected=0;
        endcase
    endfunction
    task automatic latch_pads;
        @(negedge clk);strobe[0]=1;
        @(negedge clk);strobe[0]=0;#1;
    endtask
    task automatic serial_words(input [23:0] a,input [23:0] b);
        integer bitno;
        begin
            latch_pads();
            for(bitno=0;bitno<24;bitno++) begin
                check(dut.joypad1_data[0]===a[bitno] && dut.joypad2_data[0]===b[bitno],"native 24-bit port serialization");
                @(negedge clk);clock_pad=2'b11;
                @(negedge clk);clock_pad=0;
                @(negedge clk);#1;
            end
        end
    endtask
    integer ids[8], ai[8], bi[8], si[8], ti[8];
    reg [7:0] masks[8];
    integer p,i,j,h,k,kind,ax;
    reg [7:0] expected, mask, generic_expected;
    reg [11:0] pp;
    initial begin
        ids[0]=1;ids[1]=34;ids[2]=4;ids[3]=11;ids[4]=14;ids[5]=6;ids[6]=43;ids[7]=47;
        for(i=0;i<8;i++) begin ai[i]=1;bi[i]=0;si[i]=-1;ti[i]=-1;masks[i]=8'hf3;end
        ai[3]=7;bi[3]=1;si[3]=4;ti[3]=5;masks[3]=8'hff;
        ti[5]=4;masks[5]=8'hfb;
        ai[6]=-1;bi[6]=-1;masks[6]=0;
        si[7]=4;ti[7]=5;masks[7]=8'hff;
        paddle_usb[0]=10;paddle_usb[1]=20;paddle_usb[2]=30;paddle_usb[3]=40;
        repeat(3) @(negedge clk);reset=0;
        usb0=usb(8'hff);usb1=usb(8'h5a);usb2=usb(8'h69);usb3=usb(8'h96);#1;
        check(dut.nes_joy_A===8'hff && dut.nes_joy_B===8'h5a && dut.nes_joy_C===8'h69 && dut.nes_joy_D===8'h96,
              "all four USB players work before any LLAPI report");
        valid0=1;valid1=1;type1=47;buttons1=2;
        for(i=0;i<8;i++) begin
            type0=ids[i];mask=masks[i];analog0=72'h0f8080808080808080;
            for(j=0;j<32;j++) begin
                buttons0=32'b1<<j;expected=0;
                if(j==ai[i])expected[0]=1;
                if(j==bi[i])expected[1]=1;
                if(j==si[i])expected[2]=1;
                if(j==ti[i])expected[3]=1;
                #1;
                check(dut.llapi_owned_a===mask && dut.nes_joy_A===((8'hff&~mask)|expected),"one physical button owns only its documented NES action");
                check(dut.nes_joy_B===8'h01 && dut.nes_joy_C===8'h69 && dut.nes_joy_D===8'h96,"P1 never steals or shifts P2/P3/P4");
            end
            for(k=0;k<4096;k++) begin
                buttons0=k<<8;#1;
                check(dut.nes_joy_A===(8'hff&~mask) && !dut.llapi_osd,"every numeric-key combination is ignored by standard NES and OSD");
            end
            buttons0=0;
            for(h=0;h<256;h++) begin
                analog0[71:64]=h;expected=(ids[i]==14 || ids[i]==6 || ids[i]==43)?0:hat_expected(h);#1;
                check(dut.nes_joy_A===((8'hff&~mask)|expected),"all HAT bytes including invalid values");
            end
            analog0=72'h0f8080808080808080;
            // Repeat complete-report ownership on the second physical port alone.
            valid0=0;type1=ids[i];buttons1=0;#1;
            check(dut.nes_joy_A===8'hff && dut.nes_joy_B===(8'h5a&~mask),"P2-only connection keeps USB0 on P1 and complements USB1");
            valid0=1;type1=47;buttons1=2;
        end
        for(p=0;p<2;p++) begin
            type0=p?14:6;mask=p?8'hf3:8'hfb;buttons0=0;
            for(ax=0;ax<2;ax++) for(k=0;k<256;k++) begin
                analog0=72'h0f8080808080808080;
                if(ax==0)begin analog0[7:0]=k;expected=(k<50)?8'h40:(k>200)?8'h80:0;end
                else begin analog0[15:8]=k;expected=(k<50)?8'h10:(k>200)?8'h20:0;end
                #1;check(dut.nes_joy_A===((8'hff&~mask)|expected),"5200/disc full XY ranges and strict threshold boundaries");
            end
        end
        analog0=72'h0f8080808080808080;
        // All legacy identities not in the eight explicit profiles remain generic,
        // except the already-supported Zapper/paddle peripherals and invalid IDs.
        for(kind=0;kind<256;kind++) begin
            if(kind!=1 && kind!=34 && kind!=4 && kind!=11 && kind!=14 && kind!=6 && kind!=43 && kind!=47 &&
               kind!=28 && kind!=7 && kind!=30 && kind!=41 && kind!=42) begin
                type0=kind;
                for(j=0;j<32;j++) begin
                    buttons0=32'b1<<j;
                    generic_expected={buttons0[24],buttons0[25],buttons0[26],buttons0[27],buttons0[5],
                                      ((kind==3 || kind==8)?buttons0[6]:buttons0[4]),buttons0[0],buttons0[1]};
                    #1;
                    check(dut.nes_joy_A===((kind==0 || kind==255)?8'hff:generic_expected),"native NES18, Famicom NTT71 and legacy map preserved; invalid IDs release USB");
                end
            end
        end
        type0=11;buttons0=(1<<1)|(1<<5);analog0[71:64]=4;#1;
        check(dut.llapi_osd,"Jaguar physical Down + Pause + B opens OSD");
        buttons0=(1<<0)|(1<<5);#1;check(!dut.llapi_osd,"Jaguar C does not become the new profile's B chord");
        type0=6;buttons0=(1<<0)|(1<<4);analog0=72'h0f808080808080c880;analog0[15:8]=201;#1;
        check(dut.llapi_osd,"5200 physical analog Down + Start + B opens OSD");
        type0=1;buttons0=1;analog0[71:64]=4;#1;
        check(!dut.llapi_osd,"USB Start cannot complete a physical-only OSD shortcut");
        valid0=0;#1;check(!dut.llapi_osd,"disconnected report cannot retain OSD");

        // The extracted production peripheral multiplexer retains pin priorities.
        valid0=1;valid1=1;type0=28;type1=28;buttons0=1;buttons1=2;
        usb0=usb(8'h21);usb1=usb(8'h84);#1;
        check(dut.nes_joy_A===8'h21 && dut.nes_joy_B===8'h84 && dut.joypad2_data[4:3]===2'b11,
              "Zapper uses the existing trigger/light pins; P1 gun priority and USB pads survive");
        valid0=0;#1;check(dut.joypad2_data[4:3]===2'b00,"physical P2 Zapper reaches NES peripheral port2");
        valid1=0;lightgun_en=1;trigger=1;light=0;#1;
        check(dut.joypad2_data[4:3]===2'b10,"USB/mouse Zapper fallback survives disconnect");
        lightgun_en=0;valid0=1;valid1=1;type0=42;type1=41;buttons0=1;buttons1=0;
        analog0[63:56]=36;analog1[63:56]=202;#1;
        check(dut.pdl[0]===8'd36 && dut.pdl[1]===8'd202 && dut.pdl[2]===8'd10 && dut.pdl[3]===8'd20,
              "two LLAPI paddle dials preserve the four-candidate allocation");
        check(dut.paddle_btn && dut.nes_joy_A===8'h21 && dut.nes_joy_B===8'h84,"paddle A and USB missing pad functions compose");
        valid0=0;#1;
        check(dut.pdl[0]===8'd10 && dut.pdl[1]===8'd202 && dut.pdl[2]===8'd20 && dut.pdl[3]===8'd30,
              "invalid stale paddle type42 cannot claim a dial");
        valid1=0;#1;check(dut.pdl[0]===8'd10 && dut.pdl[1]===8'd20 && dut.pdl[2]===8'd30 && dut.pdl[3]===8'd40,
              "all four USB paddle candidates return after both disconnects");
        valid0=1;type0=18;buttons0=(1<<24)|1;usb0=0;usb1=0;usb2=0;usb3=0;#1;
        check(!dut.paddle_btn,"ordinary gamepad buttons cannot leak into paddle trigger");
        for(i=0;i<4;i++) begin
            case(i)0:type0=7;1:type0=30;2:type0=41;3:type0=42;endcase
            #1;check(dut.use_llapi_paddle && dut.paddle_btn,"all four existing paddle types retain their trigger");
            valid0=0;#1;check(!dut.use_llapi_paddle && !dut.paddle_btn,"all paddle types are validity-gated");valid0=1;
        end
        valid0=0;valid1=0;buttons0=0;buttons1=0;
        usb0=usb(1);usb1=usb(2);usb2=usb(4);usb3=usb(8);status=0;
        serial_words(24'hffff01,24'hffff02);
        status[9]=1;serial_words(24'hffff02,24'hffff01);
        status[9]=0;status[10]=1;serial_words(24'h080401,24'h040802);
        status[9]=1;serial_words(24'h080402,24'h040801);
        status=0;piano=1;latch_pads();
        check(dut.joypad_bits==={15'd0,uart_data},"Miracle Piano UART serial word retained");piano=0;
        pp=12'ha53;usb0={1'b0,pp,11'd0};usb1=0;usb2=0;usb3=0;status[34:32]=6;latch_pads();
        check(dut.joypad_d4==={4'b1111,pp[7],pp[11],pp[2],pp[3]} &&
              dut.joypad_d3==={pp[6],pp[10],pp[9],pp[5],pp[8],pp[4],pp[0],pp[1]},
              "PowerPad serialization retained");
        status[34:32]=7;strobe=3'b110;#1;
        check(dut.joypad2_data[4:1]===~{pp[8],pp[9],pp[10],pp[11]},"Family Trainer active-low matrix retained");
        mic=1;#1;check(dut.joypad1_data[2],"microphone pin retained");
        $display("PASS NES production mapping/peripheral/serial blocks: %0d assertions",checks);
        $finish;
    end
endmodule
