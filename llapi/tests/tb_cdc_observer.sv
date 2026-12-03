// SPDX-License-Identifier: MIT
`timescale 1ns/1ps
module tb_cdc_observer;
    localparam WIDTH = 112;
    reg src_clk=0, dst_clk=0, src_reset=1, dst_reset=1;
    reg src_valid=0, src_update=0;
    reg [WIDTH-1:0] src_data=0;
    wire dst_valid, dst_update;
    wire [WIDTH-1:0] dst_data;
    always #10 src_clk = !src_clk;
    always #7 dst_clk = !dst_clk;
    llapi_snapshot_cdc #(.WIDTH(WIDTH)) dut(.*);

    task automatic send(input [WIDTH-1:0] data);
        wait (dut.phase == 2'd0 && !dut.returned_sync);
        @(negedge src_clk);
        src_data=data; src_valid=1; src_update=1;
        @(negedge src_clk); src_update=0;
        wait (dst_update);
        // The observer consumes the newly captured report on the next clock.
        repeat(3) @(negedge dst_clk);
        if (!dst_valid || dst_data !== data)
            $fatal(1,"Observer changed an externally visible mailbox report");
    endtask

    reg before_parity;
    reg [WIDTH-1:0] one_bit;
    integer bit_index;
    initial begin
        repeat(4) @(negedge src_clk);
        src_reset=0; dst_reset=0;
        for (bit_index=0; bit_index<WIDTH; bit_index=bit_index+1) begin
            one_bit={{(WIDTH-1){1'b0}},1'b1} << bit_index;
            before_parity=dut.audit_parity;
            send(one_bit);
            if (dut.audit_parity !== !before_parity)
                $fatal(1,"Captured raw bit %0d did not reach observer",bit_index);
            send(one_bit);
            if (dut.audit_parity !== before_parity)
                $fatal(1,"Repeated report did not exercise observer feedback");
            send(0);
            if (dut.audit_parity !== before_parity)
                $fatal(1,"Empty report unexpectedly changed observer state");
        end
        send(112'd1);
        before_parity=dut.audit_parity;
        wait (dut.phase == 2'd0 && !dut.returned_sync);
        @(negedge src_clk); src_data={WIDTH{1'b1}};
        repeat(20) @(negedge src_clk);
        if (dut.audit_parity !== before_parity || dst_data !== 112'd1)
            $fatal(1,"Uncommitted source data reached destination/observer");
        src_reset=1; dst_reset=1;
        repeat(3) @(negedge dst_clk);
        if (dut.audit_parity !== 0 || dst_valid || dst_data !== 0)
            $fatal(1,"Reset did not clear observer and captured report");
        $display("PASS observer: all112 raw bits, repeated-report feedback, empty report, uncommitted inputs and reset; mailbox outputs retained");
        $finish;
    end
    initial begin #2000000; $fatal(1,"Observer test timeout"); end
endmodule
