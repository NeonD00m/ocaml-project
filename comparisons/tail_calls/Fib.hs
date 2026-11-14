{-# LANGUAGE BangPatterns #-}

module Main (main) where

import Control.Exception (AsyncException(StackOverflow), catch, evaluate, throwIO)
import System.Environment (getArgs)
import System.Exit (ExitCode(ExitFailure), die, exitWith)
import Text.Read (readMaybe)

modulus :: Int
modulus = 1000003

-- The bangs force each Int before the next step. No chain of lazy additions.
fibTail :: Int -> Int -> Int -> Int
fibTail !remaining !a !b
  | remaining == 0 = a
  | otherwise = fibTail (remaining - 1) b ((a + b) `mod` modulus)

reportOverflow :: AsyncException -> IO ()
reportOverflow StackOverflow = do
  putStrLn "{\"status\":\"stack_overflow\",\"result\":null}"
  exitWith (ExitFailure 2)
reportOverflow exception = throwIO exception

main :: IO ()
main = do
  args <- getArgs
  n <- case args of
    [value] | Just number <- readMaybe value,
              number >= 0 && number <= 1000000000 -> pure number
    _ -> die "Usage: fib_haskell N (0 <= N <= 1000000000)"
  catch (do
    result <- evaluate (fibTail n 0 1)
    putStrLn ("{\"status\":\"ok\",\"result\":" ++ show result ++ "}"))
    reportOverflow

