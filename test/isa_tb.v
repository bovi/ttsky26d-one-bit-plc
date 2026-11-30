`timescale 1ns/1ps
`default_nettype none

module isa_tb;
    reg clk = 0;
    always #100 clk = ~clk;
    reg rst_n = 0;
    reg ena = 1;
    reg [7:0] ui_in = 0;
    reg [7:0] uio_in = 0;
    wire [7:0] uo_out, uio_out, uio_oe;
`ifdef GL_TEST
    supply1 VPWR;
    supply0 VGND;
`endif
    tt_um_bovi_one_bit_plc dut (.*);

    string vectors_path;
    integer vectors_file, fields, address, step, steps, profile;
    integer case_index = 0;
    reg [127:0] image, expected_samples;
    reg [3:0] process_inputs;
    reg [7:0] target, expected_commit;
    reg [131:0] seen_profiles [0:15];

    task tick(input integer cycles);
        repeat (cycles) begin
            @(posedge clk);
            #40; // Sample after functional gate-model outputs settle.
        end
    endtask

    task check_pins(input [7:0] expected);
        if ({uio_oe, uio_out, uo_out} !== {16'b0, expected})
            $fatal(1, "case=%0d byte=%02h image=%032h step=%0d: uo=%02h expected=%02h uio_oe=%02h uio_out=%02h",
                   case_index, target, image, step, uo_out, expected, uio_oe, uio_out);
    endtask

    initial begin
        if (!$value$plusargs("VECTORS=%s", vectors_path))
            $fatal(1, "Pass +VECTORS=<path to generated instruction vectors>");
        vectors_file = $fopen(vectors_path, "r");
        if (!vectors_file)
            $fatal(1, "Cannot open instruction vectors: %s", vectors_path);

        tick(4);
        check_pins(0);
        @(negedge clk);
        rst_n = 1;
        tick(4);
        while (!$feof(vectors_file)) begin
            fields = $fscanf(vectors_file, "%h %h %d %h %h\n",
                             image, process_inputs, steps, expected_samples, expected_commit);
            if (fields != 5)
                $fatal(1, "Malformed instruction vector at case %0d", case_index);
            target = image[8*11 +: 8];
            if (target !== (case_index / 16) || steps != (target[7:4] == 8 ? 12 : 16))
                $fatal(1, "Unexpected target %02h or scan length %0d at case %0d", target, steps, case_index);
            for (profile = 0; profile < case_index % 16; profile = profile + 1)
                if (seen_profiles[profile] === {process_inputs, image})
                    $fatal(1, "Duplicate profile at case %0d (byte=%02h)", case_index, target);
            seen_profiles[case_index % 16] = {process_inputs, image};

            // Each new programming session clears the output image, markers and FAULT.
            @(negedge clk);
            ui_in = 8'h20;
            tick(4);
            check_pins(0);
            for (address = 0; address < 16; address = address + 1) begin
                @(negedge clk);
                ui_in = 8'h20 | address[3:0];
                uio_in = image[8*address +: 8];
                tick(4);
                @(negedge clk);
                ui_in[4] = 1;
                tick(4);
                @(negedge clk);
                ui_in[4] = 0;
                tick(4);
                check_pins(address == 15 ? 8'h40 : 8'h00);
            end

            @(negedge clk);
            ui_in = {4'b0000, process_inputs};
            tick(4);
            check_pins(8'h40);
            @(negedge clk);
            ui_in[6] = 1;
            tick(3); // Two synchronizer clocks, then CAPTURE.
            check_pins(8'h40);
            for (step = 0; step < steps; step = step + 1) begin
                tick(1);
                check_pins(expected_samples[8*step +: 8]);
            end
            tick(1);
            check_pins(expected_commit);
            case_index = case_index + 1;
        end

        $fclose(vectors_file);
        if (case_index != 4096)
            $fatal(1, "Expected 4096 instruction cases, read %0d", case_index);
        $display("PASS: %0d cases covering all 256 instruction bytes, cycle-by-cycle public pins", case_index);
        $finish;
    end
endmodule

`default_nettype wire
