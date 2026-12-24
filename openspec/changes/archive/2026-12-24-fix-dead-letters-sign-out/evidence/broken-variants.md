# Evidence: the tests before and after the fix, and with parts of it broken

Run on 2026-12-24 in WSL with Python 3.12.3, from `tool/`, with `mise exec -- dart test test/dead_letters_test.dart`. Every result matches the two tables in `experiment.md`.

## Broken variants

Each variant is one edit, undone before the next. The two rows for the fix ran first and last. The list under a heading names the tests that failed.

These results are from the test as changed in pre-ship review round 1. The run before that change gave the same ones. When the test sends no interrupt, the four tests now wait for the guard against a hang. For that run only, the guard was 10 seconds instead of five minutes.

### Fix from D5: exit 0, 9 of 9 pass

### Unfixed script: exit 1, 2 of 9 pass

- a dropped sign-out warns after a refused viewer (failure)
- a dropped sign-out warns after an empty replay (failure)
- a dropped sign-out warns after a completed replay (failure)
- an interrupted sign-out warns after a refused viewer (failure)
- an interrupted sign-out warns after a completed replay (failure)
- an interrupted replay warns when the sign-out is dropped (failure)
- Ctrl-D at the code prompt ends with a short message (failure)

### Unfixed script, status ignored: exit 1, 1 of 9 pass

- a dropped sign-out warns after a refused viewer (failure)
- a dropped sign-out warns after an empty replay (failure)
- a dropped sign-out warns after a completed replay (failure)
- a refused sign-out warns after a completed replay (failure)
- an interrupted sign-out warns after a refused viewer (failure)
- an interrupted sign-out warns after a completed replay (failure)
- an interrupted replay warns when the sign-out is dropped (failure)
- Ctrl-D at the code prompt ends with a short message (failure)

### Fix, status ignored: exit 1, 8 of 9 pass

- a refused sign-out warns after a completed replay (failure)

### Fix, no warning: exit 1, 2 of 9 pass

- a dropped sign-out warns after a refused viewer (failure)
- a dropped sign-out warns after an empty replay (failure)
- a dropped sign-out warns after a completed replay (failure)
- a refused sign-out warns after a completed replay (failure)
- an interrupted sign-out warns after a refused viewer (failure)
- an interrupted sign-out warns after a completed replay (failure)
- an interrupted replay warns when the sign-out is dropped (failure)

### Fix, no exit code 1 after the finally: exit 1, 6 of 9 pass

- a dropped sign-out warns after a completed replay (failure)
- a refused sign-out warns after a completed replay (failure)
- an interrupted sign-out warns after a completed replay (failure)

### Fix, no sign-out sent: exit 1, 1 of 9 pass

- a dropped sign-out warns after a refused viewer (failure)
- a dropped sign-out warns after an empty replay (failure)
- a dropped sign-out warns after a completed replay (failure)
- a refused sign-out warns after a completed replay (failure)
- an interrupted sign-out warns after a refused viewer (failure)
- an interrupted sign-out warns after a completed replay (failure)
- an interrupted replay signs out (failure)
- an interrupted replay warns when the sign-out is dropped (failure)

### Fix, only Failed caught: exit 1, 7 of 9 pass

- an interrupted sign-out warns after a refused viewer (failure)
- an interrupted sign-out warns after a completed replay (failure)

### Fix, only KeyboardInterrupt caught: exit 1, 5 of 9 pass

- a dropped sign-out warns after a refused viewer (failure)
- a dropped sign-out warns after an empty replay (failure)
- a dropped sign-out warns after a completed replay (failure)
- an interrupted replay warns when the sign-out is dropped (failure)

### Fix, exit code 130 becomes 1: exit 1, 7 of 9 pass

- an interrupted replay signs out (failure)
- an interrupted replay warns when the sign-out is dropped (failure)

### Fix, test sends no interrupt: exit 1, 5 of 9 pass

- an interrupted sign-out warns after a refused viewer (error)
- an interrupted sign-out warns after a completed replay (error)
- an interrupted replay signs out (error)
- an interrupted replay warns when the sign-out is dropped (error)

### Fix again, all edits undone: exit 0, 9 of 9 pass

## A slow answer (pre-ship review round 1)

The fake server waited 32 seconds before it answered the replay in `a refused sign-out warns after a completed replay`. With the first version of the test, the script gave up after its own 30 seconds and the test failed on the fixed script. With the limit lifted for the fake server, the test passed after 32 seconds.

## Task 1.1: the unchanged script

This output is from the first version of the test.

```text
00:00 +0: loading test/dead_letters_test.dart
00:00 +0: a dropped sign-out warns after a refused viewer
00:00 +0 -1: a dropped sign-out warns after a refused viewer [E]
  Expected: ({String err, String out, int status}):<(err: Code requested.
            Could not sign out. The session stays valid until it expires.
            Correlia refused. Check that you are an operator or admin and that the values are right.
            , out: , status: 1)>
    Actual: ({String err, String out, int status}):<(err: Code requested.
            Correlia did not answer. List the failures again before you repeat a replay.
            , out: , status: 1)>

  package:matcher                   expect
  test/dead_letters_test.dart 68:7  main.<fn>

00:00 +0 -1: a dropped sign-out warns after an empty replay
00:00 +0 -2: a dropped sign-out warns after an empty replay [E]
  Expected: ({String err, String out, int status}):<(err: Code requested.
            Could not sign out. The session stays valid until it expires.
            Nothing was replayed.
            , out: {
              "queued": 0
            }
            , status: 1)>
    Actual: ({String err, String out, int status}):<(err: Code requested.
            Correlia did not answer. List the failures again before you repeat a replay.
            , out: {
              "queued": 0
            }
            , status: 1)>

  package:matcher                   expect
  test/dead_letters_test.dart 68:7  main.<fn>

00:00 +0 -2: a dropped sign-out warns after a completed replay
00:00 +0 -3: a dropped sign-out warns after a completed replay [E]
  Expected: ({String err, String out, int status}):<(err: Code requested.
            Could not sign out. The session stays valid until it expires.
            , out: {
              "queued": 1
            }
            , status: 1)>
    Actual: ({String err, String out, int status}):<(err: Code requested.
            Correlia did not answer. List the failures again before you repeat a replay.
            , out: {
              "queued": 1
            }
            , status: 1)>

  package:matcher                   expect
  test/dead_letters_test.dart 68:7  main.<fn>

00:00 +0 -3: a refused sign-out warns after a completed replay
00:00 +1 -3: an interrupted sign-out warns after a refused viewer
00:00 +1 -4: an interrupted sign-out warns after a refused viewer [E]
  Expected: ({String err, String out, int status}):<(err: Code requested.
            ^C
            Could not sign out. The session stays valid until it expires.
            Correlia refused. Check that you are an operator or admin and that the values are right.
            , out: , status: 1)>
    Actual: ({String err, String out, int status}):<(err: Code requested.
            ^C
            , out: , status: 130)>

  package:matcher                   expect
  test/dead_letters_test.dart 89:7  main.<fn>

00:00 +1 -4: an interrupted sign-out warns after a completed replay
00:00 +1 -5: an interrupted sign-out warns after a completed replay [E]
  Expected: ({String err, String out, int status}):<(err: Code requested.
            ^C
            Could not sign out. The session stays valid until it expires.
            , out: {
              "queued": 1
            }
            , status: 1)>
    Actual: ({String err, String out, int status}):<(err: Code requested.
            ^C
            , out: {
              "queued": 1
            }
            , status: 130)>

  package:matcher                   expect
  test/dead_letters_test.dart 89:7  main.<fn>

00:00 +1 -5: an interrupted replay signs out
00:00 +2 -5: an interrupted replay warns when the sign-out is dropped
00:00 +2 -6: an interrupted replay warns when the sign-out is dropped [E]
  Expected: ({String err, String out, int status}):<(err: Code requested.
            ^C
            Could not sign out. The session stays valid until it expires.
            , out: , status: 130)>
    Actual: ({String err, String out, int status}):<(err: Code requested.
            ^C
            Correlia did not answer. List the failures again before you repeat a replay.
            , out: , status: 1)>

  package:matcher                    expect
  test/dead_letters_test.dart 102:7  main.<fn>

00:00 +2 -6: Ctrl-D at the code prompt ends with a short message
00:00 +2 -7: Ctrl-D at the code prompt ends with a short message [E]
  Expected: 'Code requested.\r\n'
              'Code: That is not a six-digit code. Nothing was listed or replayed.\r\n'
              ''
    Actual: 'Code requested.\r\n'
              'Code: Traceback (most recent call last):\r\n'
              '  File "<string>", line 9, in <module>\r\n'
              '  File "<frozen runpy>", line 286, in run_path\r\n'
              '  File "<frozen runpy>", line 98, in _run_module_code\r\n'
              '  File "<frozen runpy>", line 88, in _run_code\r\n'
              '  File "evaluation/bundle/dead-letters", line 99, in <module>\r\n'
              '    main()\r\n'
              '  File "evaluation/bundle/dead-letters", line 83, in main\r\n'
              '    token = sign_in(args.email)\r\n'
              '            ^^^^^^^^^^^^^^^^^^^\r\n'
              '  File "evaluation/bundle/dead-letters", line 49, in sign_in\r\n'
              '    status, reply = call(\'codeSignIn/signIn\', {\'email\': email, \'code\': read_code()})\r\n'
              '                                                                       ^^^^^^^^^^^\r\n'
              '  File "evaluation/bundle/dead-letters", line 38, in read_code\r\n'
              '    code = getpass.getpass(\'Code: \') if sys.stdin.isatty() else sys.stdin.readline()\r\n'
              '           ^^^^^^^^^^^^^^^^^^^^^^^^^\r\n'
              '  File "/usr/lib/python3.12/getpass.py", line 77, in unix_getpass\r\n'
              '    passwd = _raw_input(prompt, stream, input=input)\r\n'
              '             ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^\r\n'
              '  File "/usr/lib/python3.12/getpass.py", line 148, in _raw_input\r\n'
              '    raise EOFError\r\n'
              'EOFError\r\n'
              ''
     Which: is different.
            Expected: ... r\nCode: That is not ...
              Actual: ... r\nCode: Traceback ( ...
                                    ^
             Differ at offset 26

  package:matcher                    expect
  test/dead_letters_test.dart 123:5  main.<fn>

00:00 +2 -7: Some tests failed.

Failing tests:
  test/dead_letters_test.dart: Ctrl-D at the code prompt ends with a short message
  test/dead_letters_test.dart: a dropped sign-out warns after a completed replay
  test/dead_letters_test.dart: a dropped sign-out warns after a refused viewer
  test/dead_letters_test.dart: a dropped sign-out warns after an empty replay
  ... and 3 more

Consider enabling the flag chain-stack-traces to receive more detailed exceptions.
For example, 'dart test --chain-stack-traces'.
```

## Task 1.2: the script with the two edits of design D5

This output is from the first version of the test.

```text
00:00 +0: loading test/dead_letters_test.dart
00:00 +0: a dropped sign-out warns after a refused viewer
00:00 +1: a dropped sign-out warns after an empty replay
00:00 +2: a dropped sign-out warns after a completed replay
00:00 +3: a refused sign-out warns after a completed replay
00:00 +4: an interrupted sign-out warns after a refused viewer
00:00 +5: an interrupted sign-out warns after a completed replay
00:00 +6: an interrupted replay signs out
00:00 +7: an interrupted replay warns when the sign-out is dropped
00:00 +8: Ctrl-D at the code prompt ends with a short message
00:00 +9: All tests passed!
```
