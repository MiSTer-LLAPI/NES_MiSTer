// SPDX-License-Identifier: GPL-3.0-or-later
`timescale 1ns/1ps
module tb_nes_serial;
    reg src_clk=0,dst_clk=0;
    always #10 src_clk=~src_clk;
    always #23 dst_clk=~dst_clk;
    reg reset=1,osd_open=1,locked=1;
    reg [127:0] status=0;
    reg [23:0] usb0,usb1,usb2,usb3;
    reg [7:0] paddle_usb[4];
    reg [2:0] strobe=0;
    reg [1:0] pad_clock=0;
    wire [6:0] user_out,user_in;
    wire p0_latch,p0_data,p1_latch,p1_data;
    nes_input_harness dut (
        .CLK_50M(src_clk),.clk(dst_clk),.RESET(reset),.reset_nes(reset),
        .OSD_STATUS(osd_open),.clock_locked(locked),.USER_IN(user_in),.USER_OUT(user_out),
        .status(status),.joyA(usb0),.joyB(usb1),.joyC(usb2),.joyD(usb3),.pdl_usb(paddle_usb),
        .joypad_out(strobe),.joypad_clock(pad_clock),.piano(1'b0),.raw_serial(1'b0),
        .mic(1'b0),.lightgun_en(1'b0),.trigger(1'b0),.light(1'b1),.uart_data(9'd0)
    );
    assign user_in={1'b1,user_out[5]&p1_data,user_out[4]&p1_latch,2'b11,
                        user_out[1]&p0_data,user_out[0]&p0_latch};
    llapi_test_peer peer0(src_clk,user_out[0],user_out[1],p0_latch,p0_data);
    llapi_test_peer peer1(src_clk,user_out[4],user_out[5],p1_latch,p1_data);
    integer checks=0;
    reg watch_partial=0;
    reg [111:0] held_raw;
    always @(negedge src_clk)
        if(watch_partial && dut.llapi_raw_valid && dut.llapi_raw_update)
            $fatal(1,"Partial frame emitted a valid UPDATE");
    task automatic check(input logic yes,input string message_text);
        checks++;
        if(yes !== 1'b1) $fatal(1,"%s valid=%b%b type=%0d/%0d pad=%h/%h",message_text,
            dut.use_llapi2,dut.use_llapi,dut.llapi_type,dut.llapi_type2,dut.nes_joy_A,dut.nes_joy_B);
    endtask
    task automatic clocks(input integer count);
        repeat(count) @(negedge src_clk);
    endtask
    task automatic restart;
        reset=1;clocks(10);reset=0;clocks(100);
    endtask
    function automatic [23:0] usb(input [7:0] pad);
        usb={16'd0,pad[3:0],pad[4],pad[5],pad[6],pad[7]};
    endfunction
    function automatic [103:0] report(input [7:0] kind,input [23:0] buttons,input [7:0] hat,input [7:0] dial);
        reg [103:0] r;
        begin
            r={72'h0f8080808080808080,buttons,kind};
            r[103:96]=hat;r[95:88]=dial;report=r;
        end
    endfunction
    task automatic serial_words(input [23:0] a,input [23:0] b);
        integer bitno;
        begin
            @(negedge dst_clk);strobe[0]=1;
            @(negedge dst_clk);strobe[0]=0;#1;
            for(bitno=0;bitno<24;bitno++) begin
                check(dut.joypad1_data[0]===a[bitno] && dut.joypad2_data[0]===b[bitno],"pin report reaches real NES/FourScore serial output");
                @(negedge dst_clk);pad_clock=2'b11;
                @(negedge dst_clk);pad_clock=0;
                @(negedge dst_clk);#1;
            end
        end
    endtask
    integer ids[8],ai[8];
    reg [7:0] masks[8];
    integer i,j;
    reg [23:0] raw0,raw1;
    reg [7:0] expected0,expected1;
    time before_fast;
    initial begin
        ids[0]=1;ids[1]=34;ids[2]=4;ids[3]=11;ids[4]=14;ids[5]=6;ids[6]=43;ids[7]=47;
        for(i=0;i<8;i++)begin ai[i]=1;masks[i]=8'hf3;end
        ai[3]=7;masks[3]=8'hff;masks[5]=8'hfb;masks[6]=0;masks[7]=8'hff;
        usb0=usb(8'hff);usb1=usb(8'h05);usb2=usb(8'h69);usb3=usb(8'h96);
        paddle_usb[0]=10;paddle_usb[1]=20;paddle_usb[2]=30;paddle_usb[3]=40;
        clocks(10);reset=0;osd_open=0;clocks(100);
        check(dut.nes_joy_A===8'hff && dut.nes_joy_B===8'h05 && dut.nes_joy_C===8'h69 && dut.nes_joy_D===8'h96,
              "USB fallback on all players before the first full report");
        for(i=0;i<8;i++) begin
            j=(i+3)%8;
            raw0=(24'b1<<ai[i])|24'h000100;raw1=(24'b1<<ai[j])|24'h080000;
            expected0=(8'hff&~masks[i])|((i==6)?0:((i==4||i==5)?8'h01:8'h11));
            expected1=(8'h05&~masks[j])|((j==6)?0:((j==4||j==5)?8'h01:8'h81));
            fork
                peer0.exchange(report(ids[i],raw0,0,128));
                peer1.exchange(report(ids[j],raw1,2,128));
            join
            clocks(100);
            check(dut.use_llapi && dut.use_llapi2 && dut.llapi_type===ids[i][7:0] && dut.llapi_type2===ids[j][7:0],
                  "both physical ports publish the complete independent identity");
            check(dut.nes_joy_A===expected0 && dut.nes_joy_B===expected1,"all eight controller profiles over the actual serial wire and CDC");
            check(dut.nes_joy_C===8'h69 && dut.nes_joy_D===8'h96 && !dut.llapi_osd,"keypad numbers do not move other players or open OSD");
        end
        // A new identity cannot mix with old payload bytes. Enhanced1.2 keeps
        // the complete NTT snapshot until the complete Jaguar frame commits.
        peer0.prepare_status();
        fork
            peer0.status_bytes(report(11,24'h000180,2,128),13);
            begin
                clocks(5000);
                check(dut.use_llapi && dut.nes_joy_A===expected0,"old complete snapshot remains during the next frame");
                check(dut.llapi_raw_type===8'd47 && dut.llapi_type===47,"new identity is not mixed with old bytes");
            end
        join
        clocks(800);
        clocks(100);check(dut.nes_joy_A===8'h81 && dut.llapi_type===11,"Jaguar raw A7 and Right commit together");
        peer0.status_bytes(report(1,24'h080001,4,0),13);clocks(800);
        check((dut.use_llapi && dut.llapi_type===11 && dut.nes_joy_A===8'h81)
              || (!dut.use_llapi && dut.nes_joy_A===8'hff),
              "unsolicited frame cannot replace coherent state; a repoll collision may fault to USB");
        peer0.exchange(report(11,24'h000180,2,128));clocks(100);
        check(dut.use_llapi && dut.llapi_type===11 && dut.nes_joy_A===8'h81,"requested status recovers after unsolicited traffic");
        held_raw={dut.llapi_raw_type,dut.llapi_raw_analog,dut.llapi_raw_buttons};watch_partial=1;
        peer0.prepare_status();peer0.status_bytes(report(1,24'h080001,4,0),2);clocks(100);
        check(dut.llapi_raw_valid && {dut.llapi_raw_type,dut.llapi_raw_analog,dut.llapi_raw_buttons}===held_raw
              && dut.use_llapi && dut.llapi_type===11 && dut.nes_joy_A===8'h81,
              "truncated next frame cannot replace the last complete Jaguar state");
        clocks(60000);
        check(!dut.use_llapi && dut.nes_joy_A===8'hff,"partial report watchdog restores USB without a mixed profile");
        watch_partial=0;
        peer0.exchange(report(255,24'hffffff,4,0));clocks(100);
        check(!dut.use_llapi && !dut.llapi_osd && dut.nes_joy_A===8'hff,"searching identity rejects stale pad/OSD state");
        peer0.exchange(report(0,24'hffffff,4,0));clocks(100);
        check(!dut.use_llapi && !dut.llapi_osd && dut.nes_joy_A===8'hff,"ambiguous identity0 retains the NES core's USB-only policy");
        peer0.exchange(report(18,24'h000002,16,128));clocks(100);
        check(dut.nes_joy_A===8'h01,"invalid high HAT byte is neutral for native NES through the real driver");
        osd_open=1;clocks(20);
        check(!dut.use_llapi && !dut.use_llapi2 && dut.nes_joy_A===8'hff && user_out===7'b1111111,
              "OSD invalidates both domains and releases open-drain pins");
        osd_open=0;clocks(100);
        check(!dut.use_llapi && !dut.use_llapi2,"OSD close cannot replay a held report");
        peer0.exchange(report(18,24'h000002,15,128));clocks(100);
        locked=0;clocks(20);check(!dut.use_llapi && dut.nes_joy_A===8'hff,"PLL unlock clears a report before the core clock resumes");
        locked=1;clocks(100);
        peer0.exchange(report(18,24'h000002,15,128));clocks(100);
        clocks(1000000);check(!dut.use_llapi && dut.nes_joy_A===8'hff,"unanswered polls eventually release held gamepad inputs");
        restart();
        peer0.exchange(report(28,24'h000001,15,128));clocks(100);
        check(dut.use_llapi_gun && dut.joypad2_data[4:3]===2'b11 && dut.nes_joy_A===8'hff,
              "Zapper trigger/light survive coherent transfer through Enhanced1.2");
        before_fast=$time;
        peer0.exchange(report(28,24'h000002,15,128));clocks(100);
        check($time-before_fast<2000000 && dut.joypad2_data[4:3]===2'b00,
              "Zapper's second real status request uses Enhanced1.2 immediate repoll within 2ms");
        restart();peer1.exchange(report(28,24'h000001,15,128));clocks(100);
        check(!dut.use_llapi_gun && dut.use_llapi_gun2 && dut.joypad2_data[4:3]===2'b11 && dut.nes_joy_A===8'hff,
              "physical port2 alone supplies Zapper without stealing P1's USB pad");
        restart();
        fork
            peer0.exchange(report(42,24'h000001,15,201));
            peer1.exchange(report(41,24'h000000,15,39));
        join
        clocks(100);
        check(dut.use_llapi_paddle && dut.use_llapi_paddle2 && dut.pdl[0]===8'd201 && dut.pdl[1]===8'd39 && dut.paddle_btn,
              "both real wire paddle reports retain dial and trigger paths");
        held_raw={dut.llapi_raw_type,dut.llapi_raw_analog,dut.llapi_raw_buttons};watch_partial=1;
        peer0.prepare_status();peer0.status_bytes(report(42,24'h000000,15,5),2);clocks(100);
        check(dut.llapi_raw_valid && {dut.llapi_raw_type,dut.llapi_raw_analog,dut.llapi_raw_buttons}===held_raw
              && dut.use_llapi_paddle && dut.pdl[0]===8'd201, "partial paddle report retains only the previous complete dial");
        clocks(60000);
        check(!dut.use_llapi_paddle && dut.pdl[0]===8'd10,"type42 watchdog releases the last complete paddle dial");
        watch_partial=0;
        restart();
        fork
            peer0.exchange(report(18,24'h000022,2,128));
            peer1.exchange(report(11,24'h000012,0,128));
        join
        clocks(100);
        check(dut.nes_joy_A===8'h89 && dut.nes_joy_B===8'h16,"native NES and Jaguar retain independent complete pad words");
        serial_words(24'hffff89,24'hffff16);
        status[9]=1;serial_words(24'hffff16,24'hffff89);
        status[9]=0;status[10]=1;serial_words(24'h086989,24'h049616);
        status[9]=1;serial_words(24'h086916,24'h049689);
        check(user_out[3] && user_out[6],"unused USER_IO pins are explicitly released");
        $display("PASS NES actual pin-only LLAPI + CDC + top-level integration: %0d assertions; %0d/%0d port reports",checks,peer0.reports,peer1.reports);
        $finish;
    end
    initial begin #900000000; $fatal(1,"NES wire integration timeout");end
endmodule
