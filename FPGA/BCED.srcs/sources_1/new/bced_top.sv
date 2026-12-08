`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: Hazael Magino
// 
// Create Date: 11/18/2026 10:49:20 PM
// Design Name: Digilent Nexys A7-100T (xc7a100tcsg324-1)
// Module Name: bced_top
// Project Name: BCED
// Target Devices: 
// Tool Versions: 
// Description: Top level structural integration for BCED FPGA
// Combines:
// - Uart transcievers and recievers (Source PC & Sink PC at 115200 baud rate )
// - Central 7-State FSM
// - Parity Coding scheme
// - Cyclic Hamming (7,4) Coding scheme
// - Watch dog timer to detect RX timeout (500 ms) for UART RX#1 from source PC and in RD_SNK_Corrupt state only after byte 0 arrives
// - 7 segment for led_driver error 
// - Error indicator LED
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module bced_top#(
    parameter int CLK_FREQ_HZ = 100_000_000,
    parameter int BAUD_RATE = 115_200,
    parameter int DATA_WIDTH = 64
)(
    //100 Mhz clock and cpu reset
    input logic clk, //Pin E3
    input logic rst_n, //Pin C12 (active low rst)

    //Source PC interface 
    input logic uart_txd_in, //Pin C4 (Data from source PC to FPGA Rx)
    output logic uart_rxd_out, //Pin D4 (Data from FPGA Tx#1 to source PC)

    //Sink PC Interface 
    //Bottom PMOD port pins (JB[7:12]) are used for Sink PC interface (physically the 2nd row of the PMOD header)
    output logic jb_tx, //Pins F13 (JB[8]: Encoded data to sink PC) - to be implemented in spring
    input logic jb_rx, //Pins G13 (JB[9]: Courrupted data fro Sink PC)

    //Seven segment LEDs (AN1 = State, AN0 = Scheme ID)
    output logic [7:0] an, //Pins j17, j18, t9, j14, p14, t14, k2, U13
    output logic [6:0] seg, // Pins t10, r10, k16, k13, p15, t11, L18

    output logic [2:0] led_state, //Pins h17, k15, j13 (LED[2:0 = State Code])
    output logic  led_error //Pin N14 (LED[3] = Sticky Channel Error Flag)
);

    // Scheme ID Constants (header [6:3])
    localparam [3:0] PARITY_SCHEME = 4'b0001; // Start: 0x89, End: 0x09 (9 bytes)
    localparam [3:0] HAMMING_SCHEME_7_4 = 4'b0010; // Start: 0x91, End: 0x11 (14 bytes)

    //Signals & internal connections
    logic [7:0] header_in;
    logic hdr_valid;
    logic msg_buf_full;
    logic enc_done;
    logic tx_snk_done;
    logic snk_buf_full;
    logic dec_done; 
    logic tx_src_done;
    logic [2:0] state_code;

    logic rx_src_en;
    logic mode_reg_latch;
    logic src_buf_write;
    logic enc_start;
    logic tx_snk_start;
    logic rx_snk_en;
    logic snk_buf_wr;
    logic dec_start; 
    logic tx_src_start;

    //Latched Registers
    logic [7:0] header_reg; //Holds [EOS, SCHEME[6:3], DEBUG, Sync[1:0]]
    //Buffers for data payload and code words
    logic [63:0] msg_buffer; //Buffer 8 bytes from Source PC
    logic [2:0] src_byte_cnt;
    logic [111:0] snk_buffer; //Shift buffer for the corrupted frame from Sink PC (9 bytes parity / 14 bytes cyclic (7,4)); frame ends up right-justified
    logic [3:0] snk_byte_cnt; //Counter for bytes received from sink PC
    logic [63:0] decoded_payload; //From codec bank
    logic [63:0] recovered_buffer; //Latched decoded data from TX#1
    logic codec_error_raw; //Error flag from codec bank, valid on dec_done

    //Codec bank outputs
    logic [111:0] tx_frame_112; //Encoded frame, left-justified: first byte on the wire is [111:104]
    logic [3:0] snk_num_bytes;  //Frame length in bytes for the selected scheme (9 parity, 14 cyclic 7,4)

    //Source PC UART Signals (Onboard USB-UART C4/D4)
    //Uart RX #1 
    logic [7:0] rx_data_src;
    logic rx_valid_src;

    //UART Tx #1 (Source PC) signals
    logic [7:0] tx_data_src;
    logic tx_start_src;
    logic tx_done_src;

    //Sink PC signals with pmod
    //UART Rx #2 
    logic [7:0] rx_data_snk; 
    logic rx_valid_snk;

    //UART Tx #2
    logic [7:0] tx_data_snk;
    logic tx_start_snk;
    logic tx_done_snk;

    //Assign led state
    assign led_state = state_code;

    // logic wires for Watchdog timer to detect RX timeout (500 ms) for UART RX#1 from source PC and in 
    // in RD_SNK_Corrupt state only after byte 0 arrives
    localparam WDT_MAX = 50_000_000; //50 million cycles at 100 MHz = 500 ms
    logic [25:0] wdt_cnt; //26 bits to count to 50 million cycles at 100 MHz
    logic rx_timeout; //1 cycle pulse when RX timeout occurs
    logic wdt_active; // Watchdog timer is active when in RD_SOURCE or RD_SNK_Corrupt state and at least 1 byte has been received from the sink PC
    logic wdt_kick; // Watchdog timer is stopped when a valid byte is received from the source PC or sink PC (depending on state)
    assign wdt_active = (state_code == 3'b001) || ((state_code == 3'b100) && (snk_byte_cnt > 4'd0));
    assign wdt_kick = ((state_code == 3'b001) && rx_valid_src) || ((state_code == 3'b100) && rx_valid_snk);

    //Shared port for right now until spring
    //UART Rx #1: Take data from Source PC (Pin C4)
    uart_rx #(.CLK_FREQ_HZ(CLK_FREQ_HZ),.BAUD_RATE (BAUD_RATE))
    u_rx(
    .clk (clk),
    .rst_n (rst_n),
    .rx_en (rx_src_en),
    .rx_pin (uart_txd_in),
    .rx_data (rx_data_src),
    .rx_byte_valid (rx_valid_src),
    .rx_busy ()
    );

    //UART Tx #1: Send recovered data back to source PC (Pin D4)
    uart_tx #(.CLK_FREQ_HZ(CLK_FREQ_HZ),.BAUD_RATE (BAUD_RATE))
    u_tx(
        .clk(clk),
        .rst_n (rst_n),
        .tx_start(tx_start_src),
        .tx_data(tx_data_src),
        .tx_pin(uart_rxd_out),
        .tx_busy(),
        .tx_done(tx_done_src)
    );


    //Uart Rx #2: Recieving Courrupted codeword from Sink PC (Pin G13)
    uart_rx #(.CLK_FREQ_HZ(CLK_FREQ_HZ),.BAUD_RATE (BAUD_RATE))
    u_rx_snk(
    .clk (clk),
    .rst_n (rst_n),
    .rx_en (rx_snk_en),
    .rx_pin (jb_rx),
    .rx_data (rx_data_snk),
    .rx_byte_valid (rx_valid_snk),
    .rx_busy ()
    );

    // Uart Tx #2: Sending encoded codeword to Sink PC (Pin F13)
    uart_tx #(.CLK_FREQ_HZ(CLK_FREQ_HZ),.BAUD_RATE (BAUD_RATE))
    u_tx_snk(
        .clk(clk),
        .rst_n (rst_n),
        .tx_start(tx_start_snk),
        .tx_data(tx_data_snk),
        .tx_pin(jb_tx),
        .tx_busy(),
        .tx_done(tx_done_snk)
    );


    // Finite State Machine
    bced_fsm u_fsm(
        .clk(clk),
        .rst_n(rst_n),
        .hdr_valid(hdr_valid),
        .header(header_in),
        .msg_buf_full(msg_buf_full),
        .enc_done(enc_done),
        .rx_timeout(rx_timeout),
        .snk_buf_full(snk_buf_full),
        .dec_done(dec_done),
        .tx_snk_done(tx_snk_done),
        .tx_src_done(tx_src_done),

        .rx_src_en(rx_src_en),
        .mode_reg_latch(mode_reg_latch),
        .src_buf_write(src_buf_write),
        .enc_start(enc_start),
        .tx_snk_start(tx_snk_start),
        .rx_snk_en(rx_snk_en),
        .snk_buf_wr(snk_buf_wr),
        .dec_start(dec_start),
        .tx_src_start(tx_src_start),
        .state_code(state_code)  
    );

    led_driver u_led_driver(
        .clk(clk),
        .rst_n(rst_n),
        .data_in({1'b0, state_code, header_reg[6:3]}), //Data to be displayed (This need to be assigned Led_state...will implement later)
        .an(an),
        .seg(seg)
    );

    //___________________
    //Codec Bank: 
    // Parity, Cyc_7_4
    //__________________
    bced_codec_bank u_codec_bank(
        .clk(clk),
        .rst_n(rst_n),
        .scheme_id(header_reg[6:3]),
        .enc_start(enc_start),
        .dec_start(dec_start),
        .raw_msg(msg_buffer),
        .corrupt_frame(snk_buffer),
        .encoded_frame(tx_frame_112),
        .frame_bytes(snk_num_bytes),
        .enc_done(enc_done),
        .decoded_msg(decoded_payload),
        .codec_error(codec_error_raw),
        .dec_done(dec_done)
    );

    // Watchdog Timer
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wdt_cnt <= 0;
            rx_timeout <= 1'b0;
        end else begin
            rx_timeout <= 1'b0; //Default to 0
            if(!wdt_active || wdt_kick) begin
                wdt_cnt <= 0; //Reset counter if not active or if kicked
            end else if (wdt_active) begin
                if (wdt_cnt == WDT_MAX - 1) begin
                    rx_timeout <= 1'b1; //Set timeout flag when max count is reached
                    wdt_cnt <= 0; //Reset counter after timeout
                end else begin
                    wdt_cnt <= wdt_cnt + 1'b1; //Increment counter
                end
            end
        end
    end

    //Source Ingest Data and latch data
    always_ff @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            header_reg <= 8'h00; 
            header_in <= 8'h00;
            hdr_valid <= 1'b0;
            msg_buffer <= 64'd0;
            src_byte_cnt <= 3'd0;
            msg_buf_full <= 1'b0;
        end else begin
            //1 cycle default pulse
            hdr_valid <= 1'b0;
            msg_buf_full <= 1'b0;

            //Latch scheme when FSM asserts mode_reg_latch (Bit 7 = 1) and clear header 
            // when new header is recieved and mode_reg_latch is not asserted (Bit 7 = 0)
            if (mode_reg_latch) begin
                header_reg <= header_in; //Latch the scheme from the header when FSM asserts mode_reg (Start Header : Bit 7 = 1)
            end else if(hdr_valid && (header_in[7] == 1'b0) && (header_in[1:0] == 2'b01 )) begin
                header_reg <= 8'h00; // Clear header register when new header is recieved and mode_reg_latch is not asserted
            end

            //Idle: Wait for Block Header (Start =1) or End Header (End =0) 
            if (state_code == 3'b000) begin
                src_byte_cnt <= 3'd0; //Reset byte counter when in idle state   
                if (rx_valid_src) begin
                    header_in <= rx_data_src;
                    hdr_valid <= 1'b1;
                end
            end
            //In RD_SOURCE: Ingest all 8 raw bytes from the source PC and store in msg_buffer. When 8 bytes are recieved, set msg_buf_full to 1 for 1 cycle to trigger encoding.
            else if (src_buf_write) begin
                if (rx_valid_src) begin
                    //Shift in payload bytes (MSB first)
                    msg_buffer <= {msg_buffer[55:0], rx_data_src};
                        if (src_byte_cnt == 3'd7) begin
                            src_byte_cnt <= 3'd0;
                            msg_buf_full <= 1'b1;   //All 8 bytes have been recieved
                        end else begin
                            src_byte_cnt <= src_byte_cnt + 1'b1; 
                        end
                    end
                end
            end
        end
        
    // Serialize encoded frame to Sink PC (Tx#2): snk_num_bytes bytes, MSB byte first
    // Parity: 65-bit codeword + 7 zero pads = 9 bytes. Cyclic (7,4): 112 bits = 14 bytes.
    logic [111:0] tx_snk_shift_reg;
    logic [3:0] tx_snk_bytes_left;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_snk_shift_reg <= 112'd0;
            tx_snk_bytes_left <= 4'd0;
            tx_start_snk <= 1'b0;
            tx_data_snk <= 8'd0;
            tx_snk_done <= 1'b0;
        end else begin
            tx_start_snk <= 1'b0;
            tx_snk_done <= 1'b0;

            //Trigger on entry to Tx_Snk_encoded
            if (tx_snk_start) begin
                tx_snk_shift_reg <= tx_frame_112;
                tx_data_snk <= tx_frame_112[111:104]; //Send Byte 0 
                tx_start_snk <= 1'b1;
                tx_snk_bytes_left <= snk_num_bytes; //Bytes still to be completed (incl. the one just launched)
            end else if ((tx_snk_bytes_left > 4'd0) && tx_done_snk) begin
                if (tx_snk_bytes_left == 4'd1) begin
                    tx_snk_bytes_left <= 4'd0; //Last byte has finished
                    tx_snk_done <= 1'b1; //Set done flag for 1 cycle
                end else begin
                    tx_data_snk <= tx_snk_shift_reg[103:96];
                    tx_snk_shift_reg <= {tx_snk_shift_reg[103:0], 8'h00};
                    tx_start_snk <= 1'b1;
                    tx_snk_bytes_left <= tx_snk_bytes_left - 1'b1;
                end
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            snk_buffer <= 112'd0;
            snk_byte_cnt <= 4'd0;
            snk_buf_full <= 1'b0;
        end else begin
            snk_buf_full <= 1'b0;
            if (snk_buf_wr) begin //RD_SNK_Corrupt
                if (rx_valid_snk) begin
                    snk_buffer <= {snk_buffer[103:0], rx_data_snk};
                    if(snk_byte_cnt == snk_num_bytes - 4'd1) begin //Last byte of the frame received
                        snk_byte_cnt <= 4'd0;
                        snk_buf_full <= 1'b1;
                    end else begin
                        snk_byte_cnt <= snk_byte_cnt + 1'b1;
                    end
                end
            end else begin
                snk_byte_cnt <= 4'd0;
            end
        end
    end

    //Recovered Data Serialized to be sent to Source PC (Tx#1) - 8 bytes with LED feedback

    logic [63:0] tx_src_shift_reg;
    logic [3:0] tx_src_bytes_left; 

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            recovered_buffer <= 64'd0;
            tx_src_shift_reg <= 64'd0;
            tx_src_bytes_left <= 4'd0;
            tx_start_src <= 1'b0;
            tx_data_src <= 8'b0;
            tx_src_done <= 1'b0;
            led_error <= 1'b0;
        end else begin
            tx_start_src <= 1'b0;
            tx_src_done <= 1'b0;

            // Latch decoded data and detect any error 
            if (state_code == 3'b101) begin //Decode Corrupt
                if (dec_done) begin
                    recovered_buffer <= decoded_payload;
                    if (codec_error_raw) begin
                        led_error <= 1'b1; // LED indicator to latch
                    end
                end
            end


            //Error to be cleared when returning to IDLE state for new data stream
            if (hdr_valid && (header_in[7] == 1'b0) && (header_in[1:0] == 2'b01)) begin
                led_error <= 1'b0;
            end

            if (tx_src_start) begin
                tx_src_shift_reg <= recovered_buffer;
                tx_data_src <= recovered_buffer[63:56]; //Send byte 0
                tx_start_src <= 1'b1;
                tx_src_bytes_left <= 4'd8; //8 bytes are remaining
            end else if ((tx_src_bytes_left > 4'd0) && tx_done_src) begin
                if (tx_src_bytes_left == 4'd1) begin
                    tx_src_bytes_left <= 4'd0; //All 8 bytes have been serialized
                    tx_src_done <= 1'b1; //Set done flag for 1 cycle
                end else begin
                    tx_data_src <= tx_src_shift_reg[55:48];
                    tx_src_shift_reg <= {tx_src_shift_reg[55:0], 8'h00};
                    tx_start_src <= 1'b1;
                    tx_src_bytes_left <= tx_src_bytes_left - 1'b1;
                end
            end
        end
    end
endmodule