use std::panic::{catch_unwind, AssertUnwindSafe};

use std::time::Duration;

use rustler::{Atom, Env, ResourceArc, Term};

mod owner;

mod atoms {
    rustler::atoms! {
        ok,
        error,
        native,
        contained_panic
    }
}

#[rustler::nif]
fn smoke() -> (Atom, &'static str) {
    (atoms::ok(), env!("CARGO_PKG_VERSION"))
}

#[rustler::nif]
fn translated_error() -> (Atom, Atom, &'static str) {
    (
        atoms::error(),
        atoms::native(),
        "deterministic native error",
    )
}

#[rustler::nif]
fn contained_panic() -> (Atom, Atom, &'static str) {
    let result = catch_unwind(AssertUnwindSafe(|| {
        std::panic::resume_unwind(Box::new("contained test panic"));
    }));
    match result {
        Ok(()) => (atoms::ok(), atoms::native(), "unexpected success"),
        Err(_) => (
            atoms::error(),
            atoms::contained_panic(),
            "native panic contained",
        ),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn node_open(
    env: Env<'_>,
    config: owner::NativeConfig,
) -> Result<(ResourceArc<owner::NodeResource>, owner::Ready), (String, String)> {
    owner::open(env, config)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn node_status(
    resource: ResourceArc<owner::NodeResource>,
    timeout_ms: u64,
) -> Result<owner::NativeStatus, (String, String)> {
    resource
        .status(Duration::from_millis(timeout_ms))
        .map_err(owner::NativeError::tuple)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn node_close(resource: ResourceArc<owner::NodeResource>) -> Result<(), (String, String)> {
    resource.close().map_err(owner::NativeError::tuple)
}

#[rustler::nif]
fn native_counters() -> owner::Counters {
    owner::counters()
}

fn load(env: Env<'_>, _load_info: Term<'_>) -> bool {
    env.register::<owner::NodeResource>().is_ok()
}

rustler::init!("Elixir.Corrosionex.Native", load = load);
