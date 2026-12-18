{
	description = "Language-neutral complexity and memory gates with external immutable history";
	inputs.nixpkgs.url = "github:NixOS/nixpkgs/e513db7b0a65def6f6e17bb55195dfe510871944";
	# Includes single-field record patterns (faldor20/tree-sitter-roc#54).
	inputs.roc-grammar = {
		url = "github:pmarreck/tree-sitter-roc/d50ea9dcebb5410ef990f1e5339590f38d37478e";
		flake = false;
	};
	inputs.printable-binary = {
		url = "github:pmarreck/printable_binary/cdefa95e4590fa016967e0e6ccb3b96c19c44c7e";
		flake = false;
	};
	inputs.dotfiles = { url = "github:pmarreck/dotfiles/20184a1fba9cc3fba49fa0ab6ff94431d1842ecc"; flake = false; };
	outputs = { self, nixpkgs, roc-grammar, printable-binary, dotfiles }:
		let
			moduleContract = import ./tests/nix/history-storage.nix { lib = nixpkgs.lib; };
			systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];
			all = nixpkgs.lib.genAttrs systems;
			pkgsFor = system: nixpkgs.legacyPackages.${system};
			luaFor = pkgs: pkgs.luajit.withPackages (p: [ p.lua-cjson p.luv ]);
			rocParser = pkgs: pkgs.tree-sitter.buildGrammar {
				language = "roc";
				version = roc-grammar.shortRev;
				src = roc-grammar;
			};
			# Use the same Tree-sitter build infrastructure for all seven grammars.
			parsers = pkgs: builtins.toJSON ({
				runtime = "${pkgs.tree-sitter}/lib/libtree-sitter${pkgs.stdenv.hostPlatform.extensions.sharedLibrary}";
				roc = "${rocParser pkgs}/parser";
			} // pkgs.lib.genAttrs [ "elixir" "ruby" "lua" "zig" "rust" "c" ]
				(name: "${pkgs.tree-sitter.builtGrammars."tree-sitter-${name}"}/parser"));
			# util-linux provides taskset for pinned (single-core/multicore) cases on Linux.
			tools = pkgs: [ (luaFor pkgs) pkgs.bash pkgs.coreutils pkgs.gitMinimal ] ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.util-linux ];
			package = system:
				let pkgs = pkgsFor system;
				in pkgs.stdenvNoCC.mkDerivation {
					pname = "performance-profile";
					version = "0.1.0";
					src = nixpkgs.lib.fileset.toSource {
						root = ./.;
						fileset = nixpkgs.lib.fileset.unions [ ./src ./bin ./scripts ./tests ./test ./cg ./mg ./bm ./profiling.json ./LICENSE ];
					};
					nativeBuildInputs = tools pkgs ++ [ pkgs.makeWrapper ];
					strictDeps = true;
					dontBuild = true;
					doCheck = true;
					PERFORMANCE_PARSERS = parsers pkgs;
					PERFORMANCE_PRINTABLE_BINARY = "${printable-binary}";
					CAPTURE_LIB = "${dotfiles}/bin/src/capture.bash";
					PERFORMANCE_MODULE_CONTRACT = if moduleContract then "passed" else "failed";
					checkPhase = ''
						runHook preCheck
						patchShebangs bin tests/cli test cg mg bm
						export HOME="$TMPDIR/home"
						mkdir -p "$HOME"
						git config --global user.name "profile tests"
						git config --global user.email "tests@example.invalid"
						git init -b yolo -q
						git add .
						git commit -qm fixture
						./test
						runHook postCheck
					'';
					installPhase = ''
						mkdir -p "$out/bin" "$out/share/performance-profile"
						cp -r src bin "$out/share/performance-profile/"
						cp LICENSE "$out/share/performance-profile/"
						makeWrapper "${luaFor pkgs}/bin/luajit" "$out/bin/performance-profile" \
							--add-flags "$out/share/performance-profile/bin/performance-profile" \
							--set PERFORMANCE_PRINTABLE_BINARY "${printable-binary}" \
							--set PERFORMANCE_PARSERS '${parsers pkgs}' \
							--prefix PATH ':' "${nixpkgs.lib.makeBinPath (tools pkgs)}"
					'';
					meta = {
						description = "External-history performance, complexity and memory controls";
						license = nixpkgs.lib.licenses.mit;
						mainProgram = "performance-profile";
						platforms = systems;
					};
				};
		in assert moduleContract; {
			inherit moduleContract;
			nixosModules.history-storage = import ./nix/history-storage.nix;
			packages = all (system: { default = package system; });
			apps = all (system: { default = { type = "app"; program = "${package system}/bin/performance-profile"; }; });
			checks = all (system: { package = package system; });
			devShells = all (system:
				let pkgs = pkgsFor system;
				in { default = pkgs.mkShell {
					packages = tools pkgs ++ [ pkgs.hyperfine ];
					PERFORMANCE_PARSERS = parsers pkgs;
					PERFORMANCE_PRINTABLE_BINARY = "${printable-binary}";
					CAPTURE_LIB = "${dotfiles}/bin/src/capture.bash";
					PERFORMANCE_MODULE_CONTRACT = if moduleContract then "passed" else "failed";
				}; });
		};
}
