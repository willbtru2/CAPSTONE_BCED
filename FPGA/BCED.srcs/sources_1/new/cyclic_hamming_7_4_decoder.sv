// Company: CMPE450
// Engineer:
//
// Project Name: BCED
// Module Name: cyclic_hamming_7_4_syndrome
//
// Description:
// This module calculates the 3-bit syndrome of a received
// 7-bit Cyclic Hamming (7,4) codeword using a sequential
// Linear Feedback Shift Register (LFSR).
//
// Generator Polynomial: g(x) = x^3 + x + 1
// Binary Representation: 1011
//
// The received codeword is processed one bit per clock cycle,
// starting from the most significant bit (MSB).
//
// A syndrome of 000 indicates that no error was detected.
// A nonzero syndrome indicates that an error was detected.
//
// The syndrome is passed to the next stage of the decoder,
// where the error location and correction are determined.
//
// Only have syndrome calculation
//////////////////////////////////////////////////////////////////////////////////

`timescale 1ns / 1ps

module cyclic_hamming_7_4_syndrome (

    input  logic       clk,           // FPGA system clock (100 MHz)
    input  logic       rst_n,         // Synchronous active-low reset
    input  logic       start,         // start calculation
    input  logic [6:0] received_data, // Received 7-bit codeword

    output logic [2:0] syndrome,      // Final syndrome used for error identification
    output logic       busy,          // HIGH while syndrome calculation is in progress
    output logic       done           // HIGH for one clock cycle when calculation finishes

);

    // INTERNAL SIGNALS AND REGISTERS

    // Stores a copy of the received codeword when calculation starts.
    logic [6:0] data_reg;

    // Stores the current remainder of the polynomial division.
    logic [2:0] remainder;

    // Holds the calculated next remainder before it is stored in the remainder register.
    logic [2:0] remainder_next;

    // Keeps track of which received bit is being processed.
    logic [2:0] bit_index;


    // LFSR FEEDBACK LOGIC

    // The following equations implement polynomial division
    // using the generator polynomial g(x) = x^3 + x + 1.
    //
    // S2_next = S1
    // S1_next = S0 XOR S2
    // S0_next = input_bit XOR S2
   
    // Shift the current middle bit into the highest position.
    assign remainder_next[2] = remainder[1];

    // Shift the lowest bit into the middle position and XOR
    // it with the feedback from the current highest bit.
    assign remainder_next[1] = remainder[0] ^ remainder[2];

    // Select the current received bit using bit_index and
    // XOR it with the feedback from the highest remainder bit.
    assign remainder_next[0] = data_reg[bit_index] ^ remainder[2];


    // SEQUENTIAL LOGIC

    // All storage registers update on the rising edge of clk.
    always_ff @(posedge clk) begin

       //clear the stored data.
        if (!rst_n) begin

            data_reg  <= 7'b0000000;
            remainder <= 3'b000;
            bit_index <= 3'd6;
            syndrome  <= 3'b000;
            busy      <= 1'b0;
            done      <= 1'b0;

        end

        else begin

            // Keep it LOW
            done <= 1'b0;


            //SYNDROME CALCULATION
   
            // Accept a new codeword only when start is HIGH and the module is not already processing data.
            if (start && !busy) begin

                // Store the received codeword internally.
                data_reg <= received_data;

                // Clear the remainder before starting a new polynomial division operation.
                remainder <= 3'b000;

                // Start processing from the most significant bit.
                bit_index <= 3'd6;

                // Inform the decoder that syndrome calculation is now in progress.
                busy <= 1'b1;

            end

            // PROCESS RECEIVED CODEWORD

            // While busy is HIGH, process one bit of the stored codeword during each clock cycle.
            else if (busy) begin

                // Store the next remainder calculated by the LFSR feedback equations.
                remainder <= remainder_next;

                // COMPLETE SYNDROME CALCULATION

                // The received codeword is processed from index 6 to index 0.
                // When bit_index reaches 0, the LFSR processes the final bit (least significant bit) of the received codeword.
                if (bit_index == 3'd0) begin

                    //remainder_next would be the final remainder
                    syndrome <= remainder_next;

                    // Clear busy to indicate that the module is ready to accept another codeword.
                    busy <= 1'b0;

                    // Notify the next decoder stage that the final syndrome is valid and ready to use.
                    done <= 1'b1;

                end

                else begin

                    // Move to the next received bit, processing order: 6 -> 0
                    bit_index <= bit_index - 3'd1;

                end
            end
        end
    end

endmodule
