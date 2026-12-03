`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: CMPE 450 
// Engineer: Hazael Magino
// 
// Create Date: 12/01/2026 07:16:28 PM
// Design Name: BCED Cyclic Codec Subsystem
// Module Name: cyclic_hamming_7_4_decoder
// Project Name: BCED
// Target Devices: Digilent Nexys A7-100T
// Tool Versions: 
// Description: Cyclic Hamming (7, 4) Syndrome Lookup Decoder using generator polynomial g(x) = x^3 + x + 1. 
// Instantiates cyclic_hamming_7_4_syndrome to compute the 3-bit remainder polynomial over 8 clock cycles, then performs 
// combinational single-bit error identification and correction to recover the 4-bit message payload [6:3].
// 
// Dependencies: cyclic_hamming_7_4_syndrome.sv
// 
// Revision: 1.0 - Completed syndrome mapping and bit-correction datapath
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module cyclic_hamming_7_4_decoder(
input logic clk, //100MHz clock 
    input logic rst_n,  //Synchronous active low reset
    input logic dec_start, // 1-cycle start pulse from central FSM
    input logic [6:0] received_data, // 7-bit received data from the channel [6:3]=Data, [2:0]=Parity
    
    output logic [3:0] decoded_data, //Recovered 4-bit message payload
    output logic error_detected, //Latched High if syndrome is not 0
    output logic error_corrected, //Latched High if single-bit error was fixed 
    output logic dec_done, // 1-cycle done pulse to FSM to signify completion
    output logic busy // High while decoding is in progress
    );

    //Internal Registers
    logic [6:0] rx_latch;
    logic [6:0] corrected_codeword;
    logic [2:0] syndrome_out;
    logic syndrome_done;
    logic syndrome_busy;

    //Instantiate syndrome calculation from LFSR 
    cyclic_hamming_7_4_syndrome u_syndrome_calc(
        .clk(clk),
        .rst_n(rst_n),
        .start(dec_start),
        .received_data(received_data),
        .syndrome(syndrome_out),
        .busy(syndrome_busy),
        .done(syndrome_done)
    );

    assign busy = syndrome_busy;

    // Latch codeword so it stays stable
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            rx_latch <= 7'b0000000;
        end else if(dec_start && !busy) begin
            rx_latch <= received_data;
        end
    end

    // [6:3] = 4 data bits (d3,d2,d1,d0)
    // [2:0] = 3 parity bits (r2, r1, r0)

    always_comb begin
        corrected_codeword = rx_latch; 
        case (syndrome_out)
            3'b000:
            corrected_codeword = rx_latch; //There is no error in the message

            3'b001: //x^0 % g(x) = 1 
            corrected_codeword[0] = ~rx_latch[0]; //Invert Parity bit r0

            3'b010: //x^1 % g(x) = x
            corrected_codeword[1] = ~rx_latch[1]; //Invert Parity bit r1

            3'b100: //x^2 % g(x) = x^2
            corrected_codeword[2] = ~rx_latch[2]; //Invert Parity r2

            3'b011:  //x^3 % g(x) = x + 1
            corrected_codeword[3] = ~rx_latch[3]; //Invert Data bit d0

            3'b110:  //x^4 % g(x) = x^2 + x 
            corrected_codeword[4] = ~rx_latch[4]; //Invert Data bit d1

            3'b111:  //x^5 % g(x) = x^2 + x + 1
            corrected_codeword[5] = ~rx_latch[5]; //Invert Data bit d2

            3'b101: //x^6 % g(x) = x^2 + 1
            corrected_codeword[6] = ~rx_latch[6]; //Invert Data bit d3

            default:
            corrected_codeword = rx_latch;
        endcase
    end

    //Sequential Output Latching 
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            decoded_data <= 4'b0000;
            error_corrected <= 1'b0;
            error_detected <= 1'b0; 
            dec_done <= 1'b0;
        end else begin
            dec_done <= 1'b0;

            //8-clock syndrome finishes, output the result 
            if(syndrome_done) begin
                // Take the data bits [6:3] from codeword
                decoded_data <= corrected_codeword[6:3];
                error_detected <= (syndrome_out != 3'b000);
                error_corrected <= (syndrome_out != 3'b000); //Latched high when an error correction attempt is made (valid for single-bit errors)
                dec_done <= 1'b1; //Pulses High to trigger FSM transition to next respective state
            end
        end
    end
endmodule
