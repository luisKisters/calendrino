// Safari runs this in the shared page and gives the result to the extension.
var ExtensionPreprocessingJS = {
    run(args) {
        const text = [document.title, location.href, document.body.innerText].join("\n");
        args.completionFunction({ text: text.slice(0, 60000) });
    },
};
