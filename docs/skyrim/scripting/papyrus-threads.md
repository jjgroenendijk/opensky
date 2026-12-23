---
type: Game Behaviour
title: Papyrus threads and locks
description: Which calls release the lock of a script instance, the order of waiting threads, when a native returns, and the limits of the script queues.
tags: [engine, papyrus, virtual-machine, threads]
---

# Papyrus threads and locks

A thread is one running call with everything it calls. One thread at a time holds the lock of a
script instance.

## Which calls release the lock

| Call | Releases the caller's lock |
| --- | --- |
| A function or property of another object | Yes |
| Any global function, also a native that returns at once | Yes |
| A latent native, also on self | Yes |
| A native on self that is not latent, also one that costs a frame | No |
| A function or property of self | No |
| A parent call | No |

- The caller's lock is released before the target's lock is taken. The caller takes its own lock
  back when the call returns.
- A call to an instance whose `OnInit` still runs waits until `OnInit` ends.

So between two statements the variables of a script cannot change, unless the first statement holds
a call that releases the lock. Example: after `akOther.DoThing()` a variable of self can differ,
because another event ran. After `self.DoThing()` it cannot, when `DoThing` holds no such call.

## The order of threads

- **Waiting threads** are tried first in, first out, once in each frame's script update. A thread
  that fails keeps its place.
- **A returning thread.** New calls and returns are handled before the waiting threads of the same
  update. When the lock is free, a returning thread takes it ahead of those that wait. When the lock
  is taken, the thread joins the back of the queue.
- **One update** runs in this order: set up new scripts, the queued calls and returns, the waiting
  threads, cleaning up, and then the ready threads in list order.
- **Turns.** Each ready thread runs 100 instructions and then goes back to the list.
- **Two at once.** Ready threads normally run on several processor threads at the same time, but
  never two on the same instance. One path of the game's main loop runs them one after another.

The Creation Kit wiki calls the order of waiting threads unpredictable
([Threading Notes (Papyrus)](https://ck.uesp.net/wiki/Threading_Notes_(Papyrus))).

## When a native returns

Three kinds of natives exist. The wiki lists them in
[Category:Non-delayed Native Function](https://ck.uesp.net/wiki/Category:Non-delayed_Native_Function)
and [Category:Latent Functions](https://ck.uesp.net/wiki/Category:Latent_Functions).

| Kind | Returns |
| --- | --- |
| Without delay | In the same frame |
| Delayed, the normal kind | In the script update of the next frame, and the thread goes on in that same frame |
| Latent | When its own condition is met, such as the end of a wait |

- Each thread gets one delayed native a frame, so ten in a row take about ten frames.
- Many threads can get their results in one frame. Only the time budget limits this, and at least
  one queued call is always handled.
- The "without delay" mark belongs to the native. The game sets it by script name and function name
  when it starts. It does not depend on whether the receiver's script is loaded. A mark whose
  function cannot be found at the start is logged, and that function stays delayed.
- A call to a script function never costs a frame by itself.

## The time budget

The game gives Papyrus a time budget per frame, `fUpdateBudgetMS` in the `[Papyrus]` section of
`Skyrim.ini`. The default is 1.2 ms (Creation Kit wiki, "INI Settings (Papyrus)"). The install's
`Skyrim_Default.ini` does not set it, so the default applies. The game uses 90 % of it, in these
shares:

| Work | Share |
| --- | --- |
| Setting up scripts | 5 % |
| Calls and returns | 45 % |
| Waiting threads | 40 % |
| Two cleaning steps | 5 % each |

What does not fit waits for the next frame. The budget does not limit the instructions themselves:
the turns of 100 do that.

## Limits

- **Call depth.** There is no fixed limit. All stacks share a memory limit, by default 153,600 bytes
  in pages of 128 to 512 bytes. Above it, the thread waits for memory and tries again. When no
  memory can be had at all, the log gets `Unable to push new stack frame to call S.F()`, and the
  call returns `None`.
- **Waiting events of one object.** There is no limit, and nothing is dropped.
- **The shared call queue** holds 1,024 entries, first in, first out. More go to an extra list that
  is read last in, first out. The queue of waiting threads does the same above 128.
- **Too many waiting threads.** With more than 100 for 5 seconds, the log gets
  `Suspended stack count is over our warning threshold, dumping stacks:` and the stacks. This comes
  at most once in 60 seconds.
