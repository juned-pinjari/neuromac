// SPI slave, mode 0, MSB first, oversampled by clk (f_SCLK <= f_clk / 8).
// Frame: {RW, ADDR[6:0]} then data bytes. RW = 1 is a write.
// The address increments after each data byte, so bursts work.
`timescale 1ns/1ps
`default_nettype none

module spi_slave (
    input  wire       clk,
    input  wire       rst_n,

    input  wire       sclk,
    input  wire       cs_n,
    input  wire       mosi,
    output wire       miso,

    output wire       wr_en,
    output wire [6:0] wr_addr,
    output wire [7:0] wr_data,
    output reg        rd_en,
    output wire [6:0] rd_addr,
    input  wire [7:0] rd_data
);
    wire sclk_s, cs_n_s, mosi_s;
    nm_sync #(.W(3), .RST_VAL(3'b010)) u_sync (
        .clk(clk), .rst_n(rst_n),
        .d({sclk, cs_n, mosi}), .q({sclk_s, cs_n_s, mosi_s})
    );

    reg sclk_d;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) sclk_d <= 1'b0;
        else        sclk_d <= sclk_s;

    wire rise = sclk_s & ~sclk_d;
    wire fall = ~sclk_s & sclk_d;

    reg [2:0] bitcnt;
    reg [6:0] sh_in;
    reg       data_phase;
    reg       rw;
    reg [6:0] addr;
    reg [7:0] tx;
    reg       load_pend;
    reg       just_loaded;

    assign rd_addr = addr;
    assign miso    = tx[7];

    // Write strobe on the clock that samples the last data bit.
    assign wr_en   = ~cs_n_s & rise & (bitcnt == 3'd7) & data_phase & rw;
    assign wr_addr = addr;
    assign wr_data = {sh_in, mosi_s};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bitcnt      <= 3'd0;
            sh_in       <= 7'd0;
            data_phase  <= 1'b0;
            rw          <= 1'b0;
            addr        <= 7'd0;
            tx          <= 8'd0;
            load_pend   <= 1'b0;
            just_loaded <= 1'b0;
            rd_en       <= 1'b0;
        end else begin
            rd_en <= 1'b0;

            if (cs_n_s) begin
                bitcnt      <= 3'd0;
                data_phase  <= 1'b0;
                load_pend   <= 1'b0;
                just_loaded <= 1'b0;
                tx          <= 8'd0;
            end else begin
                if (load_pend) begin
                    tx          <= rd_data;
                    rd_en       <= 1'b1;
                    load_pend   <= 1'b0;
                    just_loaded <= 1'b1;
                end

                if (rise) begin
                    sh_in  <= {sh_in[5:0], mosi_s};
                    bitcnt <= bitcnt + 3'd1;

                    if (bitcnt == 3'd7) begin
                        if (!data_phase) begin
                            rw         <= sh_in[6];
                            addr       <= {sh_in[5:0], mosi_s};
                            data_phase <= 1'b1;
                            load_pend  <= ~sh_in[6];
                        end else begin
                            load_pend <= ~rw;
                            addr      <= addr + 7'd1;
                        end
                    end
                end

                // MSB is already on MISO after a load, so skip the next fall.
                if (fall && data_phase && !load_pend) begin
                    if (just_loaded) just_loaded <= 1'b0;
                    else             tx <= {tx[6:0], 1'b0};
                end
            end
        end
    end
endmodule

`default_nettype wire
