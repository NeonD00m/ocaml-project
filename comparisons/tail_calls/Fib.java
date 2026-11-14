public final class Fib {
    private static final long MODULUS = 1_000_003L;

    // This has the same recursive structure as the OCaml and Haskell functions.
    static long fibTail(long remaining, long a, long b) {
        if (remaining == 0) {
            return a;
        }
        return fibTail(remaining - 1, b, (a + b) % MODULUS);
    }

    // Control: the same state updates, expressed as a Java loop.
    static long fibLoop(long remaining) {
        long a = 0;
        long b = 1;
        while (remaining > 0) {
            long next = (a + b) % MODULUS;
            a = b;
            b = next;
            remaining--;
        }
        return a;
    }

    public static void main(String[] args) {
        long n;
        try {
            if (args.length != 2 || !(args[0].equals("tail") || args[0].equals("loop"))) {
                throw new IllegalArgumentException();
            }
            n = Long.parseLong(args[1]);
            if (n < 0 || n > 1_000_000_000L) {
                throw new IllegalArgumentException();
            }
        } catch (IllegalArgumentException exception) {
            System.err.println("Usage: java Fib tail|loop N (0 <= N <= 1000000000)");
            System.exit(1);
            return;
        }

        try {
            long result = args[0].equals("tail") ? fibTail(n, 0, 1) : fibLoop(n);
            System.out.println("{\"status\":\"ok\",\"result\":" + result + "}");
        } catch (StackOverflowError error) {
            System.out.println("{\"status\":\"stack_overflow\",\"result\":null}");
            System.exit(2);
        }
    }
}
