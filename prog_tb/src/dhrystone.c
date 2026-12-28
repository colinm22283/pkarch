// Adapted from https://github.com/sifive/benchmark-dhrystone/tree/master

#include <stdlib.h>
#include <stdio.h>
#include <string.h>
 
// The Dhrystone rules forbid inlining procedures.
#define PROC [[gnu::noinline]] static

#define EXIT_SUCCESS 0
#define EXIT_FAILURE 1
 
typedef enum { IDENT_1, IDENT_2, IDENT_3, IDENT_4, IDENT_5 } Ident;
 
typedef char String[31];
 
typedef struct Record {
    struct Record *next;
    Ident discr;
    Ident enum_comp;
    int int_comp;
    String str_comp;
} Record;
 
// Deliberately not static, so the compiler can't assume it sees every use.
Record *ptr_glob;
Record *next_ptr_glob;
int int_glob;
bool bool_glob;
char ch_1_glob;
char ch_2_glob;
int arr_1_glob[50];
int arr_2_glob[50][50];
 
PROC Ident func_1(char ch_1, char ch_2) {
    if (ch_1 != ch_2) return IDENT_1;
    ch_1_glob = ch_1;
    return IDENT_2;
}

PROC bool func_2(const char *str_1, const char *str_2) {
    int i = 2;
    char ch = 0;
 
    while (i <= 2) {
        if (func_1(str_1[i], str_2[i + 1]) == IDENT_1) {
            ch = 'A';
            i += 1;
        }
    }
    if (ch >= 'W' && ch < 'Z') i = 7;
    if (ch == 'R') return true;
    if (strcmp(str_1, str_2) > 0) {
        int_glob = i + 7;
        return true;
    }
    return false;
}
 
PROC bool func_3(Ident val) {
    return val == IDENT_3;
}
 
PROC void proc_7(int a, int b, int *out) {
    *out = b + (a + 2);
}
 
PROC void proc_6(Ident val, Ident *out) {
    *out = val;
    if (!func_3(val)) *out = IDENT_4;
    switch (val) {
    case IDENT_1: *out = IDENT_1; break;
    case IDENT_2: *out = int_glob > 100 ? IDENT_1 : IDENT_4; break;
    case IDENT_3: *out = IDENT_2; break;
    case IDENT_4: break;
    case IDENT_5: *out = IDENT_3; break;
    }
}
 
PROC void proc_3(Record **out) {
    if (ptr_glob != nullptr) *out = ptr_glob->next;
    proc_7(10, int_glob, &ptr_glob->int_comp);
}
 
PROC void proc_1(Record *rec) {
    Record *next = rec->next;
 
    *rec->next = *ptr_glob;
    rec->int_comp = 5;
    next->int_comp = rec->int_comp;
    next->next = rec->next;
    proc_3(&next->next);
    if (next->discr == IDENT_1) {
        next->int_comp = 6;
        proc_6(rec->enum_comp, &next->enum_comp);
        next->next = ptr_glob->next;
        proc_7(next->int_comp, 10, &next->int_comp);
    } else {
        *rec = *rec->next;
    }
}
 
PROC void proc_2(int *val) {
    int i = *val + 10;
    Ident id = IDENT_2;
 
    do {
        if (ch_1_glob == 'A') {
            i -= 1;
            *val = i - int_glob;
            id = IDENT_1;
        }
    } while (id != IDENT_1);
}
 
PROC void proc_4(void) {
    bool_glob = (ch_1_glob == 'A') | bool_glob;
    ch_2_glob = 'B';
}
 
PROC void proc_5(void) {
    ch_1_glob = 'A';
    bool_glob = false;
}
 
PROC void proc_8(int arr_1[50], int arr_2[50][50], int a, int b) {
    int i = a + 5;
 
    arr_1[i] = b;
    arr_1[i + 1] = arr_1[i];
    arr_1[i + 30] = i;
    for (int j = i; j <= i + 1; ++j) arr_2[i][j] = i;
    arr_2[i][i - 1] += 1;
    arr_2[i + 20][i] = arr_1[i];
    int_glob = 5;
}

int main() {
    printf("Hello\n");

    int runs = 100;
 
    int int_1 = 0, int_2 = 0, int_3 = 0;
    Ident id = IDENT_1;
    String str_1 = "DHRYSTONE PROGRAM, 1'ST STRING";
    String str_2 = "";

    Record rec_1, rec_2;
    ptr_glob = &rec_1;
    next_ptr_glob = &rec_2;
    rec_1 = (Record){
        .next = &rec_2,
        .discr = IDENT_1,
        .enum_comp = IDENT_3,
        .int_comp = 40,
        .str_comp = "DHRYSTONE PROGRAM, SOME STRING",
    };
    arr_2_glob[8][7] = 10;

    for (int run = 1; run <= runs; ++run) {
        printf("Run %i\n", run);
        proc_5();
        proc_4();
        int_1 = 2;
        int_2 = 3;
        strcpy(str_2, "DHRYSTONE PROGRAM, 2'ND STRING");
        id = IDENT_2;
        bool_glob = !func_2(str_1, str_2);
        while (int_1 < int_2) {
            int_3 = 5 * int_1 - int_2;
            proc_7(int_1, int_2, &int_3);
            int_1 += 1;
        }
        proc_8(arr_1_glob, arr_2_glob, int_1, int_3);
        proc_1(ptr_glob);
        for (char ch = 'A'; ch <= ch_2_glob; ++ch) {
            if (id == func_1(ch, 'C')) { // never true
                proc_6(IDENT_1, &id);
                strcpy(str_2, "DHRYSTONE PROGRAM, 3'RD STRING");
                int_2 = run;
                int_glob = run;
            }
        }
        int_2 = int_2 * int_1;
        int_1 = int_2 / int_3;
        int_2 = 7 * (int_2 - int_3) - int_1;
        proc_2(&int_1);
    }
}

