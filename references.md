# References

1. P. Viola and M. Jones, "Rapid object detection using a boosted cascade of simple features," *Proc. IEEE CVPR*, 2001.
   [PDF](https://www.cs.cmu.edu/~efros/courses/LBMV07/Papers/viola-cvpr-01.pdf)

2. N. T. H. Anh, T. T. Hai, and N. T. Thuy, "Design of Hardware Accelerator for Facial Recognition System Using Convolutional Neural Networks Based on FPGA," in *Advances in Engineering Research and Application*, Lecture Notes in Networks and Systems, vol. 602, Springer, 2023.
   [Link](https://link.springer.com/chapter/10.1007/978-3-031-22200-9_45)

3. B. Land, "Video Input with VGA output," example project, ECE 5760 reference listings, Cornell University.
   [Link](https://people.ece.cornell.edu/land/courses/ece5760/DE1_SOC/HPS_peripherials/Bus_Accel_VGA_Nios_all_v2.html)

4. OpenCV, `haarcascade_frontalface_default.xml` -- pre-trained frontal-face Haar cascade.
   [Repository](https://github.com/opencv/opencv/blob/master/data/haarcascades/haarcascade_frontalface_default.xml)

5. S. Tan and Y. Guo, "FPGA Accelerated Face Detection using Haar Cascade and CNN," ECE 5760 Final Project, Cornell University, Spring 2026.
   [Project Page](https://people.ece.cornell.edu/land/courses/ece5760/FinalProjects/s2026/smt259_yg298/smt259_yg298/smt259_yg298/index.html)

## Verification

The UVM testbench under `sim/uvm/` adapts its component structure and phase/factory
boilerplate from the conventional, publicly documented UVM testbench template:

6. ChipVerify, "UVM Tutorial."
   [Link](https://www.chipverify.com/uvm/uvm-tutorial)

7. Accellera, "Universal Verification Methodology (UVM) 1.2 User's Guide" and Class Reference / base class library.
   [Link](https://www.accellera.org/downloads/standard/uvm)

8. Siemens EDA, "Verification Academy -- UVM Cookbook."
   [Link](https://verificationacademy.com/cookbook/uvm)
