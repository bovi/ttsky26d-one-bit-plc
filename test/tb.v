`default_nettype none
`timescale 1ns/1ps

// Self-checking public-interface regression. No private DUT state is accessed.
module tb;
    reg clk = 1'b0;
    always #100 clk = ~clk; // 5 MHz; functional test, not timing signoff.
    reg rst_n = 1'b0;
    reg ena = 1'b1;
    reg [7:0] ui_in = 8'b0;
    reg [7:0] uio_in = 8'b0;
    wire [7:0] uo_out;
    wire [7:0] uio_out;
    wire [7:0] uio_oe;
`ifdef GL_TEST
    wire VPWR = 1'b1;
    wire VGND = 1'b0;
`endif

    tt_um_bovi_one_bit_plc dut (
`ifdef GL_TEST
        .VPWR(VPWR), .VGND(VGND),
`endif
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .ui_in(ui_in), .uo_out(uo_out), .uio_in(uio_in),
        .uio_out(uio_out), .uio_oe(uio_oe)
    );

    reg [7:0] image [0:15];
    integer checks = 0;
    integer sections = 0;
    integer j;
    reg [3:0] pattern;
    reg [3:0] expected;
    reg atomic_check = 1'b0;
    reg [3:0] previous_q = 4'b0;
    reg previous_scan = 1'b0;

    task tick;
        input integer count;
        integer k;
        begin
            for (k = 0; k < count; k = k + 1) begin
                @(posedge clk); #20;
            end
        end
    endtask

    task require;
        input condition;
        input [639:0] description;
        begin
            if (condition !== 1'b1) begin
                $display("FAIL: %0s; outputs=%02x t=%0t", description, uo_out, $time);
                $fatal(1);
            end
            checks = checks + 1;
        end
    endtask

    task section;
        input [639:0] description;
        begin
            sections = sections + 1;
            $display("TEST %0d: %0s", sections, description);
        end
    endtask

    task reset_dut;
        begin
            atomic_check = 1'b0;
            @(negedge clk);
            rst_n = 1'b0;
            ena = 1'b1;
            ui_in = 8'b0;
            uio_in = 8'b0;
            tick(5);
            require(uo_out === 8'b0, "reset clears outputs, ready, accumulator and fault");
            @(negedge clk); rst_n = 1'b1;
            tick(5);
        end
    endtask

    task blank_image;
        integer k;
        begin
            for (k = 0; k < 16; k = k + 1) image[k] = 8'h00;
        end
    endtask

    task begin_program;
        begin
            atomic_check = 1'b0;
            @(negedge clk);
            ui_in = 8'h20; // MODE=1, RUN=0, WRITE=0.
            tick(6);
            require(uo_out === 8'b0, "program entry clears readiness, fault, Q and ACC");
        end
    endtask

    task write_word;
        input [3:0] address;
        input [7:0] value;
        begin
            @(negedge clk);
            ui_in[3:0] = address;
            ui_in[4] = 1'b0;
            uio_in = value;
            tick(4); // Minimum documented setup, high and hold intervals.
            @(negedge clk); ui_in[4] = 1'b1;
            tick(4);
            @(negedge clk); ui_in[4] = 1'b0;
            tick(4);
            require(uo_out[3:0] === 4'b0, "outputs remain clear while programming");
        end
    endtask

    task end_program;
        begin
            @(negedge clk);
            ui_in = 8'b0;
            uio_in = 8'b0;
            tick(6);
        end
    endtask

    task load_image;
        integer k;
        begin
            begin_program;
            for (k = 0; k < 16; k = k + 1) write_word(k[3:0], image[k]);
            require(uo_out[6] === 1'b1, "all sixteen writes assert READY");
            end_program;
            require(uo_out[6] === 1'b1, "READY survives leaving programming mode");
        end
    endtask

    task stop_run;
        begin
            atomic_check = 1'b0;
            @(negedge clk); ui_in[6] = 1'b0;
            tick(6);
            require(uo_out[5:0] === 6'b0, "stopping clears Q, ACC and scan pulse");
        end
    endtask

    task set_inputs;
        input [3:0] values;
        begin
            @(negedge clk); ui_in[3:0] = values;
        end
    endtask

    task start_run;
        input [3:0] values;
        begin
            set_inputs(values);
            tick(6);
            @(negedge clk);
            atomic_check = 1'b1;
            ui_in[6] = 1'b1;
        end
    endtask

    task expect_commit;
        input [3:0] values;
        integer watchdog;
        begin
            // Skip a commit pulse already consumed by the caller.
            watchdog = 0;
            while ((uo_out[5] === 1'b1) && watchdog < 100) begin
                tick(1); watchdog = watchdog + 1;
            end
            while ((uo_out[5] !== 1'b1) && watchdog < 100) begin
                tick(1); watchdog = watchdog + 1;
            end
            require(watchdog < 100, "scan completes within 100 clocks");
            if (uo_out[3:0] !== values) begin
                $display("FAIL: expected Q=%x, received Q=%x at commit", values, uo_out[3:0]);
                $fatal(1);
            end
            checks = checks + 1;
        end
    endtask

    // Measure the interval from a commit the caller has just observed.
    task expect_scan_period;
        input integer clocks;
        input [3:0] values;
        integer k;
        begin
            require(uo_out[5], "start measuring at a commit");
            for (k = 1; k <= clocks; k = k + 1) begin
                tick(1);
                require(uo_out[5] === (k == clocks), "successive commits are N + 2 clocks apart");
            end
            require(uo_out[3:0] === values, "outputs match on the timed commit");
        end
    endtask

    // Monitor the public pins throughout every test.
    always @(posedge clk) begin
        #20;
        if (rst_n) begin
            if ((uio_oe !== 8'b0) || (uio_out !== 8'b0))
                $fatal(1, "Programming bus must always remain input-only");
            if (previous_scan && uo_out[5])
                $fatal(1, "SCAN must be exactly one clock wide");
            if (atomic_check && (uo_out[3:0] !== previous_q) && !uo_out[5])
                $fatal(1, "Q changed outside the atomic scan commit");
        end
        previous_q = uo_out[3:0];
        previous_scan = uo_out[5];
    end

    initial begin
        if ($test$plusargs("TRACE")) begin
            $dumpfile("output/plc.vcd");
            $dumpvars(0, tb);
        end

        section("Reset and incomplete programs cannot execute");
        reset_dut;
        @(negedge clk); ui_in[6] = 1'b1;
        tick(40);
        require(uo_out === 8'b0, "unprogrammed core remains quiescent even with RUN");
        begin_program;
        for (j = 0; j < 15; j = j + 1) write_word(j[3:0], 8'h1d);
        write_word(4'd14, 8'h1d); // Duplicate does not replace the missing address.
        require(uo_out[6] === 1'b0, "duplicate address does not satisfy complete programming");
        end_program;
        start_run(4'hf);
        tick(40);
        require(uo_out === 8'b0, "incomplete program cannot produce outputs or scan pulses");
        stop_run;

        section("MODE and WRITE rising together, followed by a legal overwrite");
        // A high strobe on entry must stay ignored until it falls and rises again.
        @(negedge clk); ui_in = 8'h30; uio_in = 8'h1c;
        tick(8);
        @(negedge clk); ui_in[4] = 1'b0;
        tick(4);
        blank_image;
        image[1] = 8'h66; // ST Q2
        image[2] = 8'h80; // END
        for (j = 1; j < 16; j = j + 1) write_word(j[3:0], image[j]);
        require(!uo_out[6], "coincident first strobe did not mark slot zero written");
        write_word(4'd0, 8'h1c); // LD 0, replaced below.
        require(uo_out[6], "a fresh rising edge completes the image");
        write_word(4'd0, 8'h1d); // LD 1
        end_program;
        start_run(4'h0);
        expect_commit(4'h4);
        stop_run;

        section("Out-of-order complete programming and all Boolean truth tables");
        blank_image;
        image[0]=8'h10; image[1]=8'h21; image[2]=8'h64; // Q0 = I0 AND I1.
        image[3]=8'h10; image[4]=8'h31; image[5]=8'h65; // Q1 = I0 OR I1.
        image[6]=8'h12; image[7]=8'h43; image[8]=8'h66; // Q2 = I2 XOR I3.
        image[9]=8'h12; image[10]=8'h50; image[11]=8'h67; // Q3 = NOT I2.
        image[12]=8'h80;
        begin_program;
        for (j = 15; j >= 0; j = j - 1) begin
            write_word(j[3:0], image[j]);
            if (j > 0) require(uo_out[6] === 1'b0, "READY requires every distinct address");
        end
        require(uo_out[6] === 1'b1, "reverse-order complete programming accepted");
        end_program;
        for (j = 0; j < 16; j = j + 1) begin
            pattern = j[3:0];
            expected = {~pattern[2], pattern[2]^pattern[3],
                        pattern[0]|pattern[1], pattern[0]&pattern[1]};
            start_run(pattern);
            expect_commit(expected);
            require(uo_out[7] === 1'b0, "valid Boolean program is fault-free");
            stop_run;
        end

        section("Shipped Boolean example truth table");
        $readmemh("../examples/boolean_demo.hex", image);
        load_image;
        for (j = 0; j < 4; j = j + 1) begin
            pattern = j[3:0];
            expected = {~pattern[0], pattern[0]^pattern[1],
                        pattern[0]|pattern[1], pattern[0]&pattern[1]};
            start_run(pattern);
            expect_commit(expected);
            require(!uo_out[7], "Boolean example is fault-free");
            stop_run;
        end

        section("Constants, STN and reads of the working output image");
        blank_image;
        image[0]=8'h1d; image[1]=8'h64; // Q0 = 1.
        image[2]=8'h14; image[3]=8'h65; // Q1 sees earlier write Q0=1 this scan.
        image[4]=8'h1c; image[5]=8'h76; // Q2 = inverted zero.
        image[6]=8'h77; // Q3 = inverted zero, verifies STN preserves ACC.
        image[7]=8'h80;
        load_image;
        start_run(4'b0);
        expect_commit(4'hf);
        require(uo_out[4] === 1'b0, "STN does not modify the accumulator");
        stop_run;

        section("Input snapshot and atomic output commit across a full scan");
        blank_image;
        image[0]=8'h10; image[1]=8'h64;
        image[4]=8'h11; image[5]=8'h65;
        image[8]=8'h12; image[9]=8'h66;
        image[12]=8'h13; image[13]=8'h67;
        image[15]=8'h80;
        load_image;
        start_run(4'b0);
        tick(7); // First scan has captured the initial input image.
        set_inputs(4'hf); // Changes settle well before the later LD instructions.
        expect_commit(4'h0);
        expect_commit(4'hf);
        stop_run;

        section("Shipped self-hold example, with stop priority and ten-clock scans");
        $readmemh("../examples/self_hold.hex", image);
        load_image;
        start_run(4'b0001);
        expect_commit(4'h1);
        expect_scan_period(10, 4'h1);
        set_inputs(4'b0000);
        tick(6); expect_commit(4'h1); expect_commit(4'h1);
        set_inputs(4'b0010);
        tick(30); expect_commit(4'h0);
        set_inputs(4'b0011);
        tick(30); expect_commit(4'h0);
        set_inputs(4'b0000);
        tick(30); expect_commit(4'h0);
        stop_run;

        section("Shipped marker example retains a store across an interrupted scan");
        $readmemh("../examples/marker_retention.hex", image);
        load_image;
        start_run(4'h1);
        // Two synchronizer clocks, CAPTURE, then slots 0..7. Both ST M0 and
        // ST Q0 have executed, but END and COMMIT are still ahead.
        tick(11);
        require(uo_out[5:0] === 6'b010000, "pending Q0 is hidden before commit");
        @(negedge clk); ena = 1'b0; ui_in = 8'b0;
        tick(6);
        require(uo_out === 8'h40, "deselection aborts the scan and preserves READY");
        @(negedge clk); ena = 1'b1;
        start_run(4'h0);
        expect_commit(4'h1); // The completed M0 store survived the abort.
        stop_run;
        start_run(4'h0);
        expect_commit(4'h1); // M0 also survives an ordinary RUN stop.
        set_inputs(4'h3);    // Clear dominates simultaneous set.
        tick(15);
        expect_commit(4'h0);
        stop_run;
        start_run(4'h0);
        expect_commit(4'h0);
        require(!uo_out[7], "marker example is fault-free");
        stop_run;

        section("Markers survive scans, RUN stops and deselection");
        blank_image;
        image[0]=8'h18; image[1]=8'h50; image[2]=8'h68;
        image[3]=8'h64; image[4]=8'h80;
        load_image;
        start_run(4'b0);
        expect_commit(4'h1);
        expect_commit(4'h0);
        expect_commit(4'h1);
        stop_run; // Stops before the next marker store.
        start_run(4'b0);
        expect_commit(4'h0); // M0 retained 1, then inverted to 0.
        expect_commit(4'h1);
        atomic_check = 1'b0;
        @(negedge clk); ena = 1'b0;
        tick(6);
        require(uo_out[5:0] === 6'b0, "deselection halts and clears driven outputs");
        require(uo_out[6] === 1'b1, "deselection retains program readiness");
        @(negedge clk); ena = 1'b1; atomic_check = 1'b1;
        expect_commit(4'h0); // M0 also survives deselection.
        stop_run;

        section("END skips trailing instructions; slot 15 executes before auto-commit");
        blank_image;
        image[0]=8'h1d; image[1]=8'h64; image[2]=8'h80;
        image[3]=8'h65; image[4]=8'h66; image[5]=8'h67;
        load_image;
        start_run(4'b0);
        expect_commit(4'h1); expect_commit(4'h1);
        stop_run;
        blank_image;
        image[0]=8'h1d; image[15]=8'h67;
        load_image;
        start_run(4'b0);
        expect_commit(4'h8); expect_scan_period(18, 4'h8);
        stop_run;

        section("Reserved opcodes and invalid addresses set a sticky fault");
        blank_image;
        image[0]=8'h1d; image[1]=8'h90; image[2]=8'h66; image[3]=8'h8f;
        load_image; start_run(4'b0); expect_commit(4'h4); // Fault preserves ACC and execution continues.
        require(uo_out[7] === 1'b1, "reserved opcode sets FAULT");
        stop_run;
        require(uo_out[7] === 1'b1, "FAULT persists through RUN stop");
        blank_image;
        image[0]=8'h1d; image[1]=8'h60; image[2]=8'h80;
        load_image; start_run(4'b0); expect_commit(4'h0);
        require(uo_out[7] === 1'b1, "write to input address sets FAULT without output write");
        stop_run;
        blank_image;
        image[0]=8'h1e; image[1]=8'h64; image[2]=8'h80;
        load_image; start_run(4'b0); expect_commit(4'h0);
        require(uo_out[7] === 1'b1, "invalid source returns zero and sets FAULT");
        stop_run;

        section("Programming re-entry clears markers and invalidates previous readiness");
        blank_image;
        image[0]=8'h18; image[1]=8'h64; image[2]=8'h1d;
        image[3]=8'h68; image[4]=8'h80;
        load_image; start_run(4'b0);
        expect_commit(4'h0); expect_commit(4'h1);
        stop_run;
        load_image; start_run(4'b0); expect_commit(4'h0);
        stop_run;
        begin_program;
        write_word(4'd0, 8'h80);
        end_program; start_run(4'b0);
        tick(40);
        require(uo_out === 8'b0, "reprogramming requires all sixteen addresses again");
        stop_run;

        section("Programming is gated by ena and activates cleanly after deselection");
        blank_image;
        image[0]=8'h1d; image[1]=8'h64; image[2]=8'h80;
        load_image;
        @(negedge clk); ena = 1'b0; ui_in = 8'h20;
        tick(6);
        write_word(4'd0, 8'h1c); // Must not alter the stored LD 1 instruction.
        require(uo_out[6] === 1'b1, "disabled programming does not clear READY");
        @(negedge clk); ui_in = 8'b0;
        tick(6);
        @(negedge clk); ena = 1'b1;
        start_run(4'b0); expect_commit(4'h1);
        stop_run;
        @(negedge clk); ena = 1'b0; ui_in = 8'h20;
        tick(6);
        @(negedge clk); ena = 1'b1;
        tick(6);
        require(uo_out === 8'b0, "selecting with MODE high begins a new configuration session");
        end_program;

        section("Reset invalidates a previously complete program");
        load_image;
        start_run(4'b0); expect_commit(4'h1);
        reset_dut;
        start_run(4'b0); tick(40);
        require(uo_out === 8'b0, "reset requires program reload before execution");

        $display("PASS: %0d sections, %0d explicit checks; continuous OE/atomicity/pulse invariants", sections, checks);
        $finish;
    end

    initial begin
        #100000000;
        $fatal(1, "Global test timeout");
    end
endmodule
`default_nettype wire
