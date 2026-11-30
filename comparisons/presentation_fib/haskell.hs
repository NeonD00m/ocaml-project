modulo = 1000003 :: Int

-- Tail-recursive, but lazy!
fib :: Int -> Int -> Int -> Int
fib 0 a _ = a
fib n a b =
  -- [Call-by-Need]: (a + b) deferred computation tree ("thunk")
  let next = (a + b) `mod` modulo
  -- Must use `seq` to FORCE evaluation, or 10M thunks will blow the heap (space leak)!
  in next `seq` fib (n - 1) b next

main :: IO ()
main = print (fib 10000000 0 1)
