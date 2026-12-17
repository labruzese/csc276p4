#include "stdio.h"
#include "stdlib.h"
#include "fcntl.h"
#include "errno.h"
#include "inttypes.h"
#include "sys/mman.h"
#include "cuda_runtime.h"
#include "sched.h"
#include "unistd.h"

#define PAGE_SIZE (2*1024*1024)
#define PAGE_NUM 16
#define ALLOC_SIZE 1024*128


#define RET_ADDR 0x7fffd9400000
#define ARR_OFFSET 21




typedef uint32_t(*pF)(uint32_t k, uint32_t*a, uint32_t depth, uint32_t value_ptr, uint32_t arr_idx);
extern int errno;


__device__ __noinline__
uint32_t sum2(uint32_t k, uint32_t*a,  uint32_t depth,  uint32_t value_ptr, uint32_t arr_idx)
{
    uint32_t arr1[16];
    for(int i = 0; i < 16; i++){
        arr1[i] = 0xdeadbeef * a[i+depth];
    }
    arr1[arr_idx] = RET_ADDR - 0x7fff00000000;


    if(k > 0)
        return(a[value_ptr]+ sum2(k-1, a,  depth+1, value_ptr+1, arr_idx+ARR_OFFSET)+10);
    else
    {
        
        uint32_t m = 1;
        return m+a[value_ptr];
    }

}


__device__ __noinline__
uint32_t sum1(uint32_t k, uint32_t*a,  uint32_t depth,  uint32_t value_ptr, uint32_t arr_idx)
{
    uint32_t arr1[16];
    for(int i = 0; i < 16; i++){
        arr1[i] = 0xdeadbeef * a[i+depth];
    }

    arr1[arr_idx] = RET_ADDR - 0x7fff00000000;


    if(k > 0)
        return(a[value_ptr] + sum1(k-1, a,  depth+1, value_ptr+1, arr_idx+ARR_OFFSET));
    else
    {
        
        uint32_t m = 1;
        return m+a[value_ptr];
    }

}


__global__
void mem_init (uint32_t *a, bool value)
{

    for(uint64_t x = 0; x < ALLOC_SIZE/sizeof(uint32_t); x++)
        a[x] = x%1;
    a[100] = 13; //a[100] stores value_idx for sum1.
    a[101] = 0;  //a[101] stores arr_idx for sum1.

}



__global__
void k1 (uint32_t* a, uint32_t* b, uint64_t* list_start)
{
    uint32_t m = 1;
    
    pF fp[2]; //use function pointer to get the function addrs.
    fp[0] = sum1;
    fp[1] = sum2;

    m = sum1(0x1, a, 0, a[100],a[101]);
    b[0] = m;
        
}


__global__ void
link(uint64_t *page1)
{
    // rewrite sum1
    uint64_t *sum1_instr = (uint64_t*)((uint64_t)sum1 + 2336);
                    /* 0x003fde0000000f00 */
    // MOV R0, 0xd; /* 0x0000000d00007802 */
    sum1_instr[1] = 0x003fde0000000f00;
    sum1_instr[0] = 0x0000000b00007802;
    
    // jump back to the normal return location;
    int64_t  off = (int64_t)((uint64_t)sum1 + 2256)    // target
                   - (int64_t)((uint64_t)page1 + 16);  // next instruction

    uint64_t f = (uint64_t)off & ((1ULL << 50) - 1);   // 50-bit two's complement

    page1[1] = 0x003fde0003800000ULL | (f >> 32);
    page1[0] = 0x0000000000007947ULL | (f << 32);
}

int main()
{

    
    setvbuf(stdout, NULL, _IOLBF, 0);
    cudaError_t status;

    uint32_t *da;
    status = cudaMalloc((void**)&da, ALLOC_SIZE);
    if(status != cudaSuccess)
        printf("ERROR!!!\n");

    uint32_t *db;
    status = cudaMallocManaged((void**)&db, sizeof(uint32_t));
    if(status != cudaSuccess)
        printf("ERROR!!!\n");

    mem_init<<<1, 1>>>(da, 1);
    cudaDeviceSynchronize();

    uint64_t *list; 

    status = cudaMalloc(&list, PAGE_SIZE);
    if(status != cudaSuccess)
        printf("ERROR!!!\n");

    link<<<1,1>>>(list);
    cudaDeviceSynchronize();

    
    k1<<<1, 1>>>(da, db, list);
    cudaDeviceSynchronize();


    status = cudaGetLastError();
    if(status != cudaSuccess)
        printf("%s\n", cudaGetErrorString(status));
    else
        printf("%u\n", db[0]);

    return 0;
}
