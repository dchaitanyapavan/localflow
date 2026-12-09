.PHONY: cli app release serve-release test project models
cli:      ## build the localflow command-line tool
	cd engine && swift build -c release --product localflow
app:      ## build the daily-use app into build/
	tools/build_app.sh
release:  ## ad-hoc signed app + zip + checksum (build/LocalFlow.zip)
	tools/build_app.sh --release
serve-release: ## T12a: serve the release and the models on this Mac, print the install line
	tools/serve_release.sh
models:   ## give the app the models from this folder instead of downloading them
	python3 tools/install_models.py
project:  ## generate the Xcode project
	tools/get_xcodegen.sh && tools/bin/xcodegen/bin/xcodegen --spec app/project.yml
test:     ## unit tests, plus: is the Swift prompt identical to the Python one?
	cd engine && swift test
	python3 tools/check_prompt.py
