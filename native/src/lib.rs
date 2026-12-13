use godot::prelude::*;

struct FcSimExtension;

#[gdextension]
unsafe impl ExtensionLibrary for FcSimExtension {}

#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct OpenFootballRuntime {
    base: Base<RefCounted>,
}

#[godot_api]
impl OpenFootballRuntime {
    #[func]
    fn integration_status(&self) -> GString {
        GString::from("GDExtension loaded; Open Football core linked")
    }

    #[func]
    fn engine_source(&self) -> GString {
        GString::from("Open Football core (Apache-2.0)")
    }
}
