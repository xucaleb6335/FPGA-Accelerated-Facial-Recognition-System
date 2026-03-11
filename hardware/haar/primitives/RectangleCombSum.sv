`ifndef RECTANGLE_SUM_COMB_SV
`define RECTANGLE_SUM_COMB_SV

`include "../haar_feat_pkg.sv"

/*
* In order to compute the values for each pixel in the integral image, we use the following equation
* in the module:
* II(r,c) = I(r,c) + II(r-1,c) + II(r,c-1)-II(r-1,c-1)
*
* where I(r,c) is the source pixel value
* We enfore the following boundary conditions: II(r,c) = 0 whenver r = 0 OR c = 0
*/
module RectangleCombSum
    import haar_feat_pkg::*;
#(
    parameter II_DBITS = 20
)(
    input feature_kind_e         feature,
    input  logic [II_DBITS-1:0]  ii [0:3][0:3],
    output logic signed [31:0]   rsum0,
    output logic signed [31:0]   rsum1,
    output logic signed [31:0]   rsum2,
    output logic signed [31:0]   rsum3
);

////////////////////////////////////////////
/////////// 2D Prefix sum function /////////
////////////////////////////////////////////
function automatic logic signed [31:0] rsum(
    input logic [II_DBITS-1:0] grid[0:3][0:3],
    input int r, c
);
    return $signed(grid[r+1][c+1])
            - $signed(grid[r][c+1])
            - $signed(grid[r+1][c])
            + $signed(grid[r][c]);
endfunction

/////////////////////////////////////////////
/////////Wires for each type prefix sum//////
/////////////////////////////////////////////
logic signed[31:0] rs_A, rs_B, rs_C, rs_D, rs_E, rs_F;
assign rs_A = rsum(ii,0,0);
assign rs_B = rsum(ii,1,0);
assign rs_C = rsum(ii,0,1);
assign rs_D = rsum(ii,1,1);

assign rs_E = rsum(ii,2,0);
assign rs_F = rsum(ii,0,2);


/////////////////////////////////////////////
////////// OUTPUT MUX ///////////////////////
/////////////////////////////////////////////
    always_comb begin
        rsum0 = rs_A;
        rsum1 = 32'b0;
        rsum2 = 32'b0;
        rsum3 = 32'b0;
        case(feature)
            H_EDGE: begin
                rsum1 = rs_B;
            end
            V_EDGE: begin
                rsum1 = rs_C;
            end
            H_LINE: begin
                rsum1 = rs_B; rsum2 = rs_E;
            end
            V_LINE: begin
                rsum1 = rs_C; rsum2 = rs_F;
            end
            GRID:   begin
                rsum1 = rs_C; rsum2 = rs_B; rsum3 = rs_D;
            end
            default: begin
                rsum0 = 32'b0;
            end
        endcase
    end
endmodule
`endif
