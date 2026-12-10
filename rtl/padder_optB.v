/*
 * Copyright 2013, Homer Hsing <homer.hsing@gmail.com>
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
 
 /* OPTIMIZATION B (built on A): derived from padder.v.
 * - 576-bit buffer, length counter i and done flag removed
 * - 9-bit one-hot slot pointer w places each word in its 64-bit slot
 * - 0x01 pad (padder1) and final 0x80 bit (slot 8) inserted in the same
 *   cycle as the last word: no zero-padding words
 * - new ports out_last, out_final, f_busy replace f_ack
 * - buffer_full = permutation busy and more words to send */

/* "is_last" == 0 means byte number is 8, no matter what value "byte_num" is. */
/* if "in_ready" == 0, then "is_last" should be 0. */

module padder(clk, reset, in, in_ready, is_last, byte_num, buffer_full, out, out_ready, out_last, out_final, f_busy);
    input              clk, reset;
    input      [63:0]  in;
    input              in_ready, is_last;
    input      [2:0]   byte_num;
    output             buffer_full; /* to "user" module */
    output     [575:0] out;         /* to "f_permutation" module */
    output             out_ready;   /* to "f_permutation" module */
    output             out_last; 
    output             out_final;
    input              f_busy;       /* from "f_permutation" module */
    
    reg                state;       /* state == 0: user will send more input data
                                     * state == 1: user will not send any data */
    reg        [8:0]   w;           /* length of "out" buffer */
    wire       [63:0]  v0;          /* output of module "padder1" */
    wire        [63:0]  v1;          /* to be shifted into register "out" */
    wire               accept;      /* accept user input? */
    genvar             k;
    
    assign accept = (~ state) & in_ready & (~ f_busy);
    assign out_ready = accept;
    assign out_last = accept & (is_last | w[8]);
    assign out_final = accept & is_last;
    assign buffer_full = f_busy & (~ state);


    always @ (posedge clk)
      if (reset)
        w <= 9'b1;
      else if (accept)
        w <= out_last ? 9'b1 : {w[7:0], 1'b0};

    always @ (posedge clk)
      if (reset)
        state <= 0;
      else if (is_last)
        state <= 1;

    padder1 p0 (in, byte_num, v0);
    
    assign v1 = is_last ? v0 : in;
    
    generate
      for (k = 0; k < 8; k = k + 1)
        begin : SLOT
          assign out[575-64*k : 512-64*k] = w[k] ? v1 : 64'h0;
        end
    endgenerate
    assign out[63:0] = (w[8] ? v1 : 64'h0) | (is_last ? 64'h80 : 64'h0);
endmodule
