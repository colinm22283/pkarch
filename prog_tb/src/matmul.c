#include <print.h>

#define N (10)

int mat1[N][N];
int mat2[N][N];
int mat3[N][N];

int main() {
    for (int j = 0; j < N; j++) {
        for (int i = 0; i < N; i++) {
            mat1[j][i] = (i + j) % 63;
            mat2[i][j] = (i + j) % 47;
        }
    }

    /* #pragma GCC unroll 0 */
    for (int i = 0; i < N; i++) {
        /* #pragma GCC unroll 0 */
        for (int j = 0; j < N; j++) {
            int total = 0;

            #pragma GCC unroll 2
            for (int k = 0; k < N; k++) {
                total += mat1[i][k] * mat2[k][j];
                /* asm volatile ( */
                    /* "mul %0, %1, %2" : */
                    /* "=r" (total) : */
                    /* "r" (mat1[i][k]), */
                    /* "r" (mat2[k][j]) */
                /* ); */
            }

            mat3[j][i] = total;
        }
    }

    /* for (int j = 0; j < N; j++) { */
        /* for (int i = 0; i < M; i++) { */
            /* print_dec(mat3[i][j]); */
            /* print_str(" "); */
        /* } */
        /* print_str("\n"); */
    /* } */
}

