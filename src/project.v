`default_nettype none

// One-bit PLC for Tiny Tapeout SKY130.
// The instruction array intentionally has no reset. A resettable written mask
// prevents execution until every instruction has been loaded in this session.
module tt_um_bovi_one_bit_plc (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);

    // This is a stable-data, strobed interface, not an asynchronous bus FIFO.
    // The host must obey the setup/hold and strobe durations in docs/info.md.
    (* ASYNC_REG = "TRUE" *) reg [7:0] ui_meta;
    (* ASYNC_REG = "TRUE" *) reg [7:0] ui_sync;
    (* ASYNC_REG = "TRUE" *) reg [7:0] data_meta;
    (* ASYNC_REG = "TRUE" *) reg [7:0] data_sync;

    always @(posedge clk) begin
        if (!rst_n) begin
            ui_meta   <= 8'b0;
            ui_sync   <= 8'b0;
            data_meta <= 8'b0;
            data_sync <= 8'b0;
        end else begin
            ui_meta   <= ui_in;
            ui_sync   <= ui_meta;
            data_meta <= uio_in;
            data_sync <= data_meta;
        end
    end

    wire active_prog_mode = ena && ui_sync[5];
    wire active_write = active_prog_mode && ui_sync[4];
    reg previous_prog_mode;
    reg previous_write;
    wire enter_programming = active_prog_mode && !previous_prog_mode;
    wire write_rise = active_write && !previous_write;

    reg [7:0] program_memory [0:15];
    reg [15:0] written_mask;
    wire ready = &written_mask;

    reg [3:0] input_image;
    reg [3:0] output_image;
    reg [3:0] working_output;
    reg [3:0] markers;
    reg accumulator;
    reg [3:0] pc;
    reg scan_pulse;
    reg fault;

    localparam [1:0] CAPTURE = 2'd0;
    localparam [1:0] EXECUTE = 2'd1;
    localparam [1:0] COMMIT  = 2'd2;
    reg [1:0] phase;

    wire [7:0] instruction = program_memory[pc];
    wire [3:0] opcode = instruction[7:4];
    wire [3:0] operand = instruction[3:0];
    reg source_value;
    reg source_valid;

    always @* begin
        source_value = 1'b0;
        source_valid = 1'b1;
        case (operand)
            4'h0: source_value = input_image[0];
            4'h1: source_value = input_image[1];
            4'h2: source_value = input_image[2];
            4'h3: source_value = input_image[3];
            4'h4: source_value = working_output[0];
            4'h5: source_value = working_output[1];
            4'h6: source_value = working_output[2];
            4'h7: source_value = working_output[3];
            4'h8: source_value = markers[0];
            4'h9: source_value = markers[1];
            4'ha: source_value = markers[2];
            4'hb: source_value = markers[3];
            4'hc: source_value = 1'b0;
            4'hd: source_value = 1'b1;
            default: source_valid = 1'b0;
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            previous_prog_mode <= 1'b0;
            previous_write     <= 1'b0;
            written_mask       <= 16'b0;
            input_image        <= 4'b0;
            output_image       <= 4'b0;
            working_output     <= 4'b0;
            markers            <= 4'b0;
            accumulator        <= 1'b0;
            pc                 <= 4'b0;
            scan_pulse         <= 1'b0;
            fault              <= 1'b0;
            phase              <= CAPTURE;
        end else begin
            previous_prog_mode <= active_prog_mode;
            previous_write     <= active_write;
            scan_pulse         <= 1'b0;

            if (!ena) begin
                // Deselection is a halt, not a configuration or marker reset.
                input_image    <= 4'b0;
                output_image   <= 4'b0;
                working_output <= 4'b0;
                accumulator    <= 1'b0;
                pc             <= 4'b0;
                phase          <= CAPTURE;
            end else if (enter_programming) begin
                // A coincident first write edge is deliberately ignored.
                written_mask   <= 16'b0;
                input_image    <= 4'b0;
                output_image   <= 4'b0;
                working_output <= 4'b0;
                markers        <= 4'b0;
                accumulator    <= 1'b0;
                pc             <= 4'b0;
                fault          <= 1'b0;
                phase          <= CAPTURE;
            end else if (active_prog_mode) begin
                input_image    <= 4'b0;
                output_image   <= 4'b0;
                working_output <= 4'b0;
                accumulator    <= 1'b0;
                pc             <= 4'b0;
                phase          <= CAPTURE;
                if (write_rise) begin
                    program_memory[ui_sync[3:0]] <= data_sync;
                    written_mask[ui_sync[3:0]]   <= 1'b1;
                end
            end else if (!ui_sync[6] || !ready) begin
                input_image    <= 4'b0;
                output_image   <= 4'b0;
                working_output <= 4'b0;
                accumulator    <= 1'b0;
                pc             <= 4'b0;
                phase          <= CAPTURE;
            end else begin
                case (phase)
                    CAPTURE: begin
                        input_image    <= ui_sync[3:0];
                        working_output <= output_image;
                        accumulator    <= 1'b0;
                        pc             <= 4'b0;
                        phase          <= EXECUTE;
                    end
                    EXECUTE: begin
                        case (opcode)
                            4'h0: begin end // NOP; operand ignored.
                            4'h1: begin // LD
                                accumulator <= source_value;
                                if (!source_valid) fault <= 1'b1;
                            end
                            4'h2: begin // AND
                                accumulator <= accumulator & source_value;
                                if (!source_valid) fault <= 1'b1;
                            end
                            4'h3: begin // OR
                                accumulator <= accumulator | source_value;
                                if (!source_valid) fault <= 1'b1;
                            end
                            4'h4: begin // XOR
                                accumulator <= accumulator ^ source_value;
                                if (!source_valid) fault <= 1'b1;
                            end
                            4'h5: accumulator <= !accumulator; // NOT
                            4'h6, 4'h7: begin // ST / STN
                                case (operand)
                                    4'h4: working_output[0] <= accumulator ^ opcode[0];
                                    4'h5: working_output[1] <= accumulator ^ opcode[0];
                                    4'h6: working_output[2] <= accumulator ^ opcode[0];
                                    4'h7: working_output[3] <= accumulator ^ opcode[0];
                                    4'h8: markers[0] <= accumulator ^ opcode[0];
                                    4'h9: markers[1] <= accumulator ^ opcode[0];
                                    4'ha: markers[2] <= accumulator ^ opcode[0];
                                    4'hb: markers[3] <= accumulator ^ opcode[0];
                                    default: fault <= 1'b1;
                                endcase
                            end
                            4'h8: begin end // END; handled below.
                            default: fault <= 1'b1; // Reserved opcode: NOP + fault.
                        endcase
                        if ((opcode == 4'h8) || (pc == 4'hf)) begin
                            phase <= COMMIT;
                        end else begin
                            pc <= pc + 4'd1;
                        end
                    end
                    COMMIT: begin
                        output_image <= working_output;
                        scan_pulse   <= 1'b1;
                        pc           <= 4'b0;
                        phase        <= CAPTURE;
                    end
                    default: begin
                        // Recover safely from an invalid controller state.
                        output_image   <= 4'b0;
                        working_output <= 4'b0;
                        accumulator    <= 1'b0;
                        pc             <= 4'b0;
                        phase          <= CAPTURE;
                        fault          <= 1'b1;
                    end
                endcase
            end
        end
    end

    assign uo_out = {fault, ready, scan_pulse, accumulator, output_image};
    assign uio_out = 8'b0;
    assign uio_oe = 8'b0;

    // ui_in[7] is reserved. The synchronizers intentionally sample all bits.
    wire _unused = &{ui_sync[7], 1'b0};

endmodule

`default_nettype wire
