package = "toybox"
version = "dev-1"
source = {
	url = "file://.",
}
dependencies = {
	"lua >= 5.4",
	"tinytoml >= 1.0, < 2.0",
	"inspect >= 3.1, < 4.0",
}
build = {
	type = "none",
}
