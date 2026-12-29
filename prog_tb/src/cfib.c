#include <stdio.h>

int main() {
    int a = 1, b = 1;

    for (int i = 0; i < 30 - 2; i++) {
        int c = a;
        a = a + b;
        b = c;
    }

    printf("30th fibonacci number = %i\n", a);
}
