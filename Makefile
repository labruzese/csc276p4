test: test.cu
	nvcc test.cu -g -G -O0 -o test -arch=sm_75

