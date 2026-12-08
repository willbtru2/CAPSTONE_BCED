`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 12/07/2026 04:06:57 PM
// Design Name: 
// Module Name: cyclic_hamming_7_4_codec
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module cyclic_hamming_7_4_codec(
    input logic clk,
    input logic rst_n,
    input logic enc_start,
    input logic dec_start,
    input logic [63:0] data_in, //16 x 4-bit messages to be encoded
    input logic [111:0] received_data, //16 x 7-bit codewords to be decoded (14 bytes)
    
    output logic [111:0] encoded_data, //16 x 7-bit codewords to be transmitted (14 bytes)
    output logic enc_done,
    output logic [63:0] decoded_data, //16 x 4-bit recovered payload
    output logic error_detected,
    output logic error_corrected,
    output logic dec_done
    );

    logic [15:0] enc_done_vec;
    logic [15:0] dec_done_vec;
    logic [15:0] err_det_vec;
    logic [15:0] err_corr_vec;

    genvar i;
    generate
        for (i=0; i<16; i= i+1) begin : gen_blk // Generate 16 instances of the encoder and decoder for parallel processing
            cyclic_hamming_7_4_encoder u_enc(
                .clk(clk),
                .rst_n(rst_n),
                .enc_start(enc_start), // 1-cycle start pulse from central FSM
                .data_in(data_in[i*4 +: 4]), // Select 4 bits for each instance
                .encoded_data(encoded_data[i*7 +: 7]), // Select 7 bits for each instance
                .enc_done(enc_done_vec[i]) // 1-cycle done pulse to FSM to signify completion
            );

            cyclic_hamming_7_4_decoder u_dec(
                .clk(clk),
                .rst_n(rst_n),
                .dec_start(dec_start), // 1-cycle start pulse from central FSM
                .received_data(received_data[i*7 +: 7]), // Select 7 bits for each instance 
                .decoded_data(decoded_data[i*4 +: 4]),  // Select 4 bits for each instance
                .error_detected(err_det_vec[i]), // HIGH if an error is detected in the received codeword
                .error_corrected(err_corr_vec[i]), // HIGH if a single-bit error was corrected in the received codeword
                .dec_done(dec_done_vec[i]), // 1-cycle done pulse to FSM to signify completion
                .busy() 
            );
        end
    endgenerate

    // All 16 generated instances finish on the exact same cycle; 
    // Or reduce error flags across all 16 blocks

    assign enc_done = &enc_done_vec; 
    assign dec_done = &dec_done_vec;  
    assign error_detected = |err_det_vec; // HIGH if an error is detected in any of the received codewords
    assign error_corrected = |err_corr_vec; // HIGH if a single-bit error was corrected in any of the received codewords
endmodule
