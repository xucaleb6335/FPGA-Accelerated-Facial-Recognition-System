`ifndef INTEGRAL_IMAGE_PKG_SV
`define INTEGRAL_IMAGE_PKG_SV

package integral_image_pkg;
    typedef enum logic [1:0] {
        IDLE,
        LOAD
    } state_t;
endpackage

`endif
