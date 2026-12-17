import { createGetUrl } from "fumadocs-core/source";

export const appName = "Centurion";
export const siteUrl = "https://centurion.paradoxum.dev";
export const siteDescription = "A flexible and extensible command framework for Roblox, for both Luau and roblox-ts.";
export const docsRoute = "/docs";
export const docsImageRoute = "/og/docs";

// fill this with your actual GitHub info, for example:
export const gitConfig = {
	user: "paradoxuum",
	repo: "centurion",
	branch: "main",
};

const getDocsUrl = createGetUrl(docsRoute);

export function getPageMarkdownUrl(page: { slugs: string[]; locale?: string }) {
	const segments = [...page.slugs];
	if (segments.length === 0) {
		segments.push("index.md");
	} else {
		segments[segments.length - 1] += ".md";
	}

	return { segments, url: getDocsUrl(segments, page.locale) };
}

/** @returns page slugs */
export function decodeMarkdownUrl(segments: string[]) {
	if (segments.length === 0) return [];

	const out = [...segments];
	out[out.length - 1] = out[out.length - 1].replace(/\.md$/, "");
	if (out.length === 1 && out[0] === "index") out.pop();
	return out;
}

/** The title, description and link preview tags for a page. `path` starts with a slash. */
export function pageMeta({ title, description, path }: { title: string; description?: string; path: string }) {
	const content = description ?? siteDescription;
	return [
		{ title },
		{ name: "description", content },
		{ property: "og:title", content: title },
		{ property: "og:description", content },
		{ property: "og:url", content: siteUrl + path },
	];
}
