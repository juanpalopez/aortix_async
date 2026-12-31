# aortix_async

A server for [aortix](https://github.com/pichxyaponn/aortix) apps whose `.host_*` routes wait: for a database, another server or a timer. Such a route is an `async fn` on [Cardio](https://github.com/juanpalopez/cardio), and thousands of them can wait at once without holding up anything else.

With `aortix.serve`, a `HostHandler` runs on its worker's event loop, so one that waits holds up every other connection of that worker. If your routes never wait, use `aortix.serve`: you gain nothing here.

Early days: this needs Blood 0.0.28, aortix 0.5.1 and Cardio 0.1.0, and all of them still change often.

## Install

There is no release yet, so pin a commit. In your package, with the newest commit of this repository in place of `<commit>`:

```sh
caps=Clock,Fs,Net,Process,Scheduler,Stdio
blood pkg add github:pichxyaponn/aortix@v0.5.1 --path packages/aortix --caps $caps
blood pkg add github:juanpalopez/cardio@v0.1.0 --caps Clock,Net,Scheduler
blood pkg add github:juanpalopez/aortix_async --rev <commit> --caps $caps
```

Your package names all three because your code uses all three. Add `aortix_async` last. `async fn` needs Cardio's translator, the command `cardio-await`. Install it once on each computer:

```sh
blood pkg fetch && sh "$(blood pkg info cardio | sed -n 's/^ *cached: //p')/install-await.sh"
```

## Use

Put this in `main.ablood`, in a package whose `entry` is `hello.main`:

```blood
namespace hello

const USER: u64 = 1

async fn user(ctx: aortix.HostCtx) -> aortix.Res needs { std.sys.Clock } fails { aortix.HttpError } {
    let id: u64 = ctx.param_u64("id") ?? fail .BadRequest { msg: "the id is a number" }
    await cardio.sleep(std.time.seconds(1))
    aortix.text("user $id")
}

/// Every handler that a route may start.
pub async enum Handler { user }

layer Routes: aortix.AppFactory {
    fn build() -> aortix.App<()> {
        aortix.App.new()
            .static_text("/", "hello")
            .host_get("/users/:id", USER)
    }
}

pub fn main() fails { std.sys.IoError, std.Malformed } {
    provide { std.sys.Host, std.tasks.PoolTasks, aortix.AccessLogger.None, aortix.HostHandler.None, Routes } {
        aortix_async.serve<Handler>(
            "127.0.0.1:3000",
            4,
            { tag, ctx => if tag == USER { .Some(user_handler(user(ctx.clone()))) } else { .None } },
            { move h, mut cx => cardio.settle(try handler_step(move h, mut cx)) },
            { move h, mut cx => handler_cancel(move h, mut cx) },
        )?
    }
}
```

```sh
cardio-await run --release hello.main
curl localhost:3000/users/1
```

- `serve` takes the address, the number of workers, and three functions. The first starts the handler for a route's tag; the other two pass on to what `cardio-await` writes for the `async enum`.
- Where the first function gives `.None`, your `HostHandler` answers, as in `aortix.serve`.
- Blocking code in an `async fn` still holds up its worker. Cardio can [run it on another thread](https://cardio.bloodpkgs.org/).

[`examples/async_api`](examples/async_api/main.ablood) also shares data between handlers, and calls another server with a time limit.

## What works

As in `aortix.serve`: hooks, rate limits, `422` validation, CORS, `.on_error`, compression, access logs, OpenAPI docs, pull streams, the timeouts and limits of `AppConfig`, and a graceful stop on `SIGINT` and `SIGTERM`.

Not here:

- Live `SseHub` subscriptions and WebSockets are answered with `503`, and `.with_sse_publish` reaches nobody.
- The app has no state of its own (`App<()>`), as with several workers in aortix. Share data with the handlers as the example does.

## How fast

Measured with aortix 0.4.2 and 4 workers on 4 CPUs, with the load from the same machine (Linux x86_64):

| | `aortix.serve` | `aortix_async.serve` |
|---|---|---|
| Requests that each wait 1 s | 40 take 10.0 s | 4,000 take 1.7 to 2.0 s |
| `GET /` while 40 of those run | up to 9.8 s | under 1 ms |
| Static route, requests/s | 239,000 to 266,000 | 240,000 to 255,000 |
| Dynamic route, requests/s | 257,000 to 277,000 | 250,000 to 265,000 |
| `HostHandler` route that doesn't wait, requests/s | 260,000 to 268,000 | 225,000 to 251,000 |

The last three rows are three short `wrk` runs each, so take them as rough.

## Working on it

```sh
blood pkg fetch
blood check
blood test --timeout 20
blood lint
cardio-await --check
sh scripts/check_readme.sh
```

`src/conn.blood` is one connection, `src/serve.blood` the server around it. Edit `examples/async_api/main.ablood`, not the `main.blood` beside it: `cardio-await` writes that one. `scripts/check_readme.sh` builds and runs the program above in a new package that fetches the last commit, as a user would.
