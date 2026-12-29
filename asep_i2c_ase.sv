// asep_i2c_ase (7.5) : I2C encapsulator - byte, bulk and configuration mode.
// Payload stream (p_*) by format:
//   bulk write          : c_length write data bytes
//   bulk ACK/NACK       : (c_length+3) flags MSB first {slave, offs[15:8], offs[7:0], wdata0, ...};
//                         unused bits of the last byte are forced to 1 here
//   bulk read response  : c_length read data bytes (address flags come from c_rsp_ack)
//   config write / rsp  : c_naddr bytes {offset length flag, slave address[6:0]}
//   all others          : no payload
module asep_i2c_ase (
  input  wire        clk, rst_n,
  input  wire        c_valid,
  output wire        c_ready,
  input  wire        c_follow,
  input  wire [1:0]  c_ts_mode,
  input  wire [31:0] c_ts,
  input  wire [7:0]  c_cmd_id,
  input  wire [1:0]  c_mode,                   // 10 byte, 00 bulk, 01 configuration
  input  wire        c_err,                    // I2C bus hang-up
  input  wire [2:0]  c_fmt,                    // 0 write, 1 read, 2 ack/nack, 3 read response
  // byte mode (Table 7-15)
  input  wire        c_bm_data, c_bm_nack, c_bm_ack, c_bm_stop, c_bm_start,
  input  wire [7:0]  c_bm_byte,
  // bulk mode (Tables 7-17..7-24)
  input  wire        c_addr_mode,              // 1: current location
  input  wire [7:0]  c_slave_addr,
  input  wire [15:0] c_offset, c_length,
  input  wire [2:0]  c_rsp_ack,                // {slave, offs[15:8], offs[7:0]}, 0 = ACK
  // configuration mode (Tables 7-26..7-29)
  input  wire [3:0]  c_naddr,
  input  wire [5:0]  c_clk_rate,
  input  wire        c_cfg_ok,                 // 1: write succeeded
  input  wire        p_valid,
  output wire        p_ready,
  input  wire [31:0] p_data,
  input  wire [2:0]  p_cnt,
  input  wire        p_last,
  output wire        m_valid,
  input  wire        m_ready,
  output wire [31:0] m_data,
  output wire [2:0]  m_cnt,
  output wire        m_last,
  output wire        len_err
);
  reg [7:0]   b2;
  reg [103:0] rest;                            // bytes mHB+3 ...
  always_comb begin
    b2 = {c_mode[1], c_err, c_mode[0], 5'd0}; rest = 104'h0;
    case (c_mode)
      2'b10: begin
        b2[4:0] = {c_bm_data, c_bm_nack, c_bm_ack, c_bm_stop, c_bm_start};
        rest = {c_bm_byte, 96'h0};
      end
      2'b00: begin
        b2[3:0] = {c_addr_mode, c_fmt};
        case (c_fmt)
          3'd2:    rest = {c_length, c_slave_addr, 80'h0};
          3'd3:    rest = {c_length, c_slave_addr, c_rsp_ack, 5'h1F, 72'h0};
          default: rest = {c_slave_addr, c_offset, c_length, 64'h0};
        endcase
      end
      default: begin
        b2[2:0] = c_fmt;
        rest = {4'd0, c_naddr, (c_fmt == 3'd2) ? {7'd0, c_cfg_ok} : {2'd0, c_clk_rate}, 88'h0};
      end
    endcase
  end
  wire [127:0] th = {c_cmd_id, b2, rest, 8'h0};
  wire known, hcrc, nocrc, tail2; wire [4:0] tlen; wire [20:0] plen;
  assign {known, hcrc, nocrc, tail2, tlen, plen} = asep_pkg::layout(asep_pkg::ST_I2C, th);

  // force unused ACK/NACK bits of the last byte to 1
  reg       ackpkt; reg [2:0] used;            // used bits in last byte, 0 = all eight
  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) begin ackpkt <= 1'b0; used <= 3'd0; end
    else if (c_valid && c_ready) begin
      ackpkt <= (c_mode == 2'b00) && (c_fmt == 3'd2);
      used   <= c_length[2:0] + 3'd3;
    end
  wire [7:0]  ones = (used == 3'd0) ? 8'h00 : (8'hFF >> used);
  wire [31:0] mask = (ackpkt && p_last && p_cnt != 3'd0)
                     ? ({ones, 24'h0} >> {p_cnt - 3'd1, 3'b000}) : 32'h0;

  asep_pkt_tx u_tx (.clk(clk), .rst_n(rst_n), .d_valid(c_valid), .d_ready(c_ready),
    .d_stype(asep_pkg::ST_I2C), .d_follow(c_follow), .d_ts_mode(c_ts_mode), .d_ts(c_ts),
    .d_thdr(th), .d_tlen(tlen), .d_hcrc(hcrc), .d_nocrc(nocrc), .d_has_pay(plen != 21'd0),
    .d_plen(plen), .d_plen_chk(known), .d_tail_en(tail2), .d_tail(16'h0),
    .p_valid(p_valid), .p_ready(p_ready), .p_data(p_data | mask), .p_cnt(p_cnt), .p_last(p_last),
    .m_valid(m_valid), .m_ready(m_ready), .m_data(m_data), .m_cnt(m_cnt), .m_last(m_last), .len_err(len_err));
endmodule
