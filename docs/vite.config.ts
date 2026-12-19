import tailwindcss from "@tailwindcss/vite";
import { tanstackStart } from "@tanstack/react-start/plugin/vite";
import react from "@vitejs/plugin-react";
import { fumadocsMdx } from "fumadocs-mdx/vite";
import { nitro } from "nitro/vite";
import { defineConfig } from "vite";

export default defineConfig({
	server: {
		port: 3000,
	},
	plugins: [
		fumadocsMdx(),
		tailwindcss(),
		tanstackStart({
			prerender: {
				enabled: true,
				crawlLinks: true,
				// links to a section count as separate pages, but are written to the same file. The
				// server that renders them also serves files already written, so it can read one while
				// it's being replaced and save the page as empty
				filter: ({ path }) => !path.includes("#"),
			},

			pages: [
				{
					path: "/docs",
				},
				{
					path: "/api/search",
				},
				{
					path: "llms-full.txt",
				},
				{
					path: "llms.txt",
				},
			],
		}),
		react(),
		// please see https://tanstack.com/start/latest/docs/framework/react/guide/hosting#nitro for guides on hosting
		// the site is fully prerendered and served as static files. Cloudflare presets prerender
		// through `wrangler pages dev`, which rejects the `--host` flag nitro passes to it, so
		// prerender with node-server instead and deploy `.output/public`
		nitro({ preset: "node-server" }),
	],
	resolve: {
		tsconfigPaths: true,
		alias: {
			tslib: "tslib/tslib.es6.js",
		},
	},
});
