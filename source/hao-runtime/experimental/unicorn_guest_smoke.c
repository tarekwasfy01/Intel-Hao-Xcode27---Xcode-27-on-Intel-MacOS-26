int main(void)
{
    unsigned long result;
    __asm__ volatile("mov x0, #40\nadd x0, x0, #2\nmov %0, x0"
                     : "=r"(result) : : "x0");
    return (int)result;
}
