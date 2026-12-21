# The keys every harness shares, by action. Each harness renders the actions it
# can bind into its own format; Rex passes these chords to a harness that
# scrolls its own transcript (features/rex/lua/sysinit/bindings.lua).
{
  scroll = {
    halfPageUp = "ctrl+u";
    halfPageDown = "ctrl+d";
    top = "ctrl+shift+u";
    bottom = "ctrl+shift+d";
  };
}
