# The command `agent` (the service and its CLI), and the Python package agent_runner.
{
  lib,
  python3Packages,
  pyrefly,
}:
# buildPythonPackage rather than -Application, so other packages can depend on agent_runner too.
python3Packages.buildPythonPackage {
  pname = "agent-runner";
  version = "1";
  pyproject = true;
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./pyproject.toml
      (lib.fileset.fileFilter (f: f.hasExt "py") ./agent_runner)
      (lib.fileset.fileFilter (f: f.hasExt "py") ./tests)
    ];
  };
  build-system = [ python3Packages.setuptools ];
  # The ACP Python SDK (agentclientprotocol/python-sdk) and the API's web stack.
  dependencies = with python3Packages; [
    agent-client-protocol
    pydantic
    fastapi
    starlette
    uvicorn
    httpx
  ];
  nativeCheckInputs = [
    python3Packages.pytest
    pyrefly
  ];
  # The live smoke tests (tests/test_live.py) skip here: the sandbox has no sign-in.
  checkPhase = ''
    runHook preCheck
    pyrefly check --progress-bar=no
    pytest -q -p no:cacheprovider tests
    runHook postCheck
  '';
  pythonImportsCheck = [ "agent_runner" ];
  meta = {
    description = "Coding agents' sessions over the Agent Client Protocol";
    homepage = "https://github.com/apockill/agents-cli";
    mainProgram = "agent";
  };
}
