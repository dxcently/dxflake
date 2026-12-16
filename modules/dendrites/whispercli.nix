# whispercli — whisper.cpp, with the model already bound to a command.
#
# `whisper take.wav -ml 1 -sow -oj -of take` is whisper-cli with -m filled in.
# That indirection is the point: the model is a /nix/store path, and a store
# path written into a script or a shell history is unrooted — a `nix-collect-
# garbage` takes it and the script dies later with no error saying why. Binding
# it here puts it in the closure, where the system profile holds it.
#
# `-ml 1 -sow -oj` is the form that matters: one JSON record per word with its
# offsets, which is the only thing an edit can be cut from (auto-editor's
# `--edit subtitle` reads the .srt built from it). whisper-cpp ships twelve
# binaries and all of them are here; `whisper` is the defaulted entry point.
{ pkgs, ... }:
let
  model = pkgs.fetchurl {
    url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en.bin";
    hash = "sha256-xhONbVjsyDIgl+D5h8MvG+i7ChhTKj+I9zTRu/nEHl0=";
  };
in
{
  config = {
    environment.systemPackages = [
      pkgs.whisper-cpp
      (pkgs.writeShellScriptBin "whisper" ''
        exec ${pkgs.whisper-cpp}/bin/whisper-cli -m ${model} "$@"
      '')
    ];
  };
}
