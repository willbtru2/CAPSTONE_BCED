`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 12/07/2026 08:07:47 PM
// Design Name: Design module for BCED codec bank
// Module Name: bced_codec_bank
// Project Name: BCED
// Target Devices: 
// Tool Versions: 
// Description: Encapsulates the BCED codec bank, which includes the encoder and decoder modules. 
// The module takes in a 64-bit raw message and outputs a 112-bit encoded frame. 
// It also takes in a 112-bit encoded frame and outputs a 64-bit decoded message. 
// The module has control signals for starting encoding and decoding, as well as signals indicating 
// when encoding and decoding are complete. Additionally, it provides a signal for any codec errors that may occur during the process.
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module bced_codec_bank(
    input logic clk,
    input logic rst_n,
    input logic [3:0] scheme_id, // header _reg[6:3]
    input logic enc_start, // 1-cycle pulse from FSM
    input logic dec_start, // 1-cycle pulse from FSM
    input logic [63:0] raw_msg, //64-bit message to be encoded
    input logic [111:0] corrupt_frame, //112-bit corrupted frame
    output logic [111:0] encoded_frame, //112-bit encoded frame
    output logic [3:0] frame_bytes, // number of bytes in the frame
    output logic enc_done, // encoding complete signal
    output logic [63:0] decoded_msg, //64-bit decoded message
    output logic codec_error, // codec error signal
    output logic dec_done // decoding complete signal
    );

    //________________________
    //Scheme ID Constants
    //________________________
    localparam logic [3:0] SCHEME_PARITY = 4'b0001; //9 - bytes
    localparam logic [3:0] SCHEME_CYC_7_4 = 4'b0010; //14 - bytes
    
    //Per-codec control signals and wires
    logic parity_enc_start, parity_dec_start;
    logic [64:0] parity_encoded;
    logic [63: 0] parity_decoded;
    logic parity_enc_done, parity_dec_done, parity_codec_error;

    logic cyc_7_4_enc_start, cyc_7_4_dec_start;
    logic [111:0] cyc_7_4_encoded;
    logic [63:0] cyc_7_4_decoded;
    logic cyc_7_4_enc_done, cyc_7_4_dec_done, cyc_7_4_error;

    //________________________
    //Input Demux
    //________________________

    always_comb begin
        //Default values
        parity_enc_start = 1'b0;
        parity_dec_start = 1'b0;
        cyc_7_4_enc_start = 1'b0;
        cyc_7_4_dec_start = 1'b0;

        case (scheme_id)

            SCHEME_PARITY: begin
                parity_enc_start = enc_start;
                parity_dec_start = dec_start;
            end

            SCHEME_CYC_7_4: begin
                cyc_7_4_enc_start = enc_start;
                cyc_7_4_dec_start = dec_start;
            end

            default: begin
                //fallback to parity scheme if an invalid scheme_id is provided
                parity_enc_start = enc_start;
                parity_dec_start = dec_start;
            end
        endcase
    end

    //________________________
    //Codec Instantiations
    //________________________

    //Parity Codec[Scheme ID: 0001]: 64-bit message to 65-bit codeword (9 bytes)
    parity_codec #(.DATA_WIDTH(64)) u_parity_codec(
        .clk(clk),
        .rst_n(rst_n),
        .enc_start(parity_enc_start),
        .dec_start(parity_dec_start),
        .data_in(raw_msg),
        .received_data(corrupt_frame[71:7]), // 9 bytes shift into [71:0]; top 65 bits = codeword
        .encoded_data(parity_encoded),
        .enc_done(parity_enc_done),
        .decoded_data(parity_decoded),
        .dec_done(parity_dec_done),
        .parity_error(parity_codec_error)
    );

    //Cyclic (7,4) Codec[Scheme ID: 0010]: 64-bit message to 112-bit codeword (14 bytes)
    cyclic_hamming_7_4_codec u_cyc_7_4_codec(
        .clk(clk),
        .rst_n(rst_n),
        .enc_start(cyc_7_4_enc_start),
        .dec_start(cyc_7_4_dec_start),
        .data_in(raw_msg),
        .received_data(corrupt_frame[111:0]), //All 14 bytes fill 
        .encoded_data(cyc_7_4_encoded),
        .enc_done(cyc_7_4_enc_done),
        .decoded_data(cyc_7_4_decoded),
        .dec_done(cyc_7_4_dec_done),
        .error_detected(cyc_7_4_error),
        .error_corrected() // Not used in this design, but can be connected if needed
    );

    //________________________
    //Output Mux
    //________________________

    always_comb begin
        //Default values: simple parity
        encoded_frame = {parity_encoded, 47'd0};
        frame_bytes = 4'd9;
        enc_done = parity_enc_done;
        dec_done = parity_dec_done;
        decoded_msg = parity_decoded;
        codec_error = parity_codec_error;

        case (scheme_id)

            SCHEME_PARITY: begin
                encoded_frame = {parity_encoded, 47'd0};
                enc_done = parity_enc_done;
                dec_done = parity_dec_done;
                codec_error = parity_codec_error;
                decoded_msg = parity_decoded;
                frame_bytes = 4'd9; // 9 bytes for parity scheme
            end

            SCHEME_CYC_7_4: begin
                encoded_frame = cyc_7_4_encoded;
                enc_done = cyc_7_4_enc_done;
                dec_done = cyc_7_4_dec_done;
                codec_error = cyc_7_4_error;
                decoded_msg = cyc_7_4_decoded;
                frame_bytes = 4'd14; // 14 bytes for cyclic (7,4) scheme
            end

            default: begin
                //fallback to parity scheme if an invalid scheme_id is provided
                enc_done = parity_enc_done;
                dec_done = parity_dec_done;
                codec_error = parity_codec_error;
                decoded_msg = parity_decoded;
                frame_bytes = 4'd9; // 9 bytes for parity scheme
            end
        endcase
    end

endmodule
