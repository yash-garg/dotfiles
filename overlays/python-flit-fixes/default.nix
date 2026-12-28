_inputs: _final: prev: {
  calibre-web = prev.calibre-web.overrideAttrs (old: {
    pythonRelaxDeps = true;
    dontCheckPythonMetadata = true;
  });

  python3Packages = prev.python3Packages.overrideScope (
    _pyFinal: pyPrev: {
      flask-dance = pyPrev.flask-dance.overridePythonAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace pyproject.toml --replace-fail 'flit_core >=3.2,<4' 'flit_core >=3.2'
        '';
      });
      flask-principal = pyPrev.flask-principal.overridePythonAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace pyproject.toml \
            --replace-fail 'author = [{ name = "Ali Afshar" }]' 'authors = [{ name = "Ali Afshar" }]' \
            --replace-fail 'flit_core<4' 'flit_core'
        '';
      });
      comicapi = pyPrev.comicapi.overridePythonAttrs (old: {
        pythonRelaxDeps = (old.pythonRelaxDeps or [ ]) ++ [ "importlib-metadata" ];
      });
    }
  );
}
