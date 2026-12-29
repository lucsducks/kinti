//
//  AgentProviderCatalog.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Names for the coding agents and AI services the feed can mention. The feed
//  accepts any id, so nothing here is required: an unknown one gets a readable
//  name made from its id, and initials instead of an icon. No service's logo is
//  included.
//
//  Foundation only, so it can be unit-tested without the app.
//

import Foundation

enum AgentProviderCatalog {
    /// An agent's hooks and CodexBar may call the same product differently.
    static func canonicalID(for source: String) -> String {
        let id = source.lowercased()
        return aliases[id] ?? id
    }

    static func name(for source: String) -> String {
        let id = canonicalID(for: source)
        return names[id] ?? readableName(from: source)
    }

    static func isKnown(_ source: String) -> Bool {
        names[canonicalID(for: source)] != nil
    }

    /// Up to two letters: "OR" for OpenRouter, "ZA" for z.ai, "GE" for Gemini.
    static func initials(for source: String) -> String {
        let name = name(for: source)
        let words = name.split { !$0.isLetter && !$0.isNumber }
        guard let first = words.first else { return "?" }
        if words.count > 1, let second = words.dropFirst().first {
            return (String(first.prefix(1)) + String(second.prefix(1))).uppercased()
        }
        let capitals = first.filter(\.isUppercase)
        if capitals.count > 1, capitals.count < first.count { return String(capitals.prefix(2)) }
        return String(first.prefix(2)).uppercased()
    }

    /// Whether what someone typed finds this provider, by name, id or a name
    /// it had before.
    static func matches(_ source: String, search: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        let id = canonicalID(for: source)
        return ([name(for: source), id, source] + (otherNames[id] ?? [])).contains {
            $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// "brand-new_agent" → "Brand New Agent". Kept as is if it has capitals.
    private static func readableName(from id: String) -> String {
        guard id == id.lowercased() else { return id }
        let words = id.split { "-_. ".contains($0) }
        guard !words.isEmpty else { return id }
        return words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    private static let aliases = [
        "claude-code": "claude",
        "codex-cli": "codex",
        "gemini-cli": "gemini",
        "copilot-cli": "copilot",
        "github-copilot": "copilot",
        "droid": "factory",
        "cursor-agent": "cursor",
        "qwen-code": "qwen",
        "agy": "antigravity",
    ]

    private static let otherNames = [
        "cursor": ["Cursor"],
        "factory": ["Factory"],
        "kimi": ["Moonshot"],
        "copilot": ["GitHub Copilot"],
        "zai": ["Zhipu"],
    ]

    /// Agents and code hosts that have no plan limit to show.
    static let withoutLimits: Set<String> = ["github", "gitlab", "hermes", "qwen", "auggie", "goose", "crush", "cline"]

    /// Code hosts and agents CodexBar has no limits for, then its providers.
    static let names: [String: String] = [
        "github": "GitHub", "gitlab": "GitLab", "hermes": "Hermes", "qwen": "Qwen Code",
        "auggie": "Auggie", "goose": "Goose", "crush": "Crush", "cline": "Cline",

        "abacus": "Abacus AI", "abliteration": "abliteration.ai", "aerostack": "Aerostack", "aiand": "ai&",
        "aixy": "Aixy", "alibaba": "Alibaba", "alibabatokenplan": "Alibaba Token Plan", "amp": "Amp",
        "antigravity": "Antigravity", "atlascloud": "Atlas Cloud", "augment": "Augment",
        "azureopenai": "Azure OpenAI", "bedrock": "AWS Bedrock", "bifrost": "Bifrost", "chatbox": "Chatbox AI",
        "chutes": "Chutes", "claude": "Claude", "claudeplatform": "Claude Platform", "clawrouter": "ClawRouter",
        "clinepass": "ClinePass", "codebuff": "Codebuff", "coderabbit": "CodeRabbit", "codex": "Codex",
        "commandcode": "Command Code", "copilot": "Copilot", "cosmic": "Cosmic AI", "crof": "Crof",
        "cursor": "Grok Build", "deepgram": "Deepgram", "deepinfra": "DeepInfra", "deepseek": "DeepSeek",
        "devin": "Devin", "devpass": "DevPass", "doubao": "Doubao", "elevenlabs": "ElevenLabs", "exa": "Exa",
        "factory": "Droid", "fal": "fal", "fireworks": "Fireworks", "flora": "FLORA", "futureagi": "Future AGI",
        "gemini": "Gemini", "gitkraken": "GitKraken AI", "googledeveloper": "Google Developer Program",
        "grok": "Grok", "groq": "Groq", "helmcode": "Helmcode", "huggingface": "Hugging Face",
        "hyper": "Charm Hyper", "ibmbob": "IBM Bob", "jetbrains": "JetBrains AI", "kilo": "Kilo",
        "kimi": "Kimi Code", "kiro": "Kiro", "langdock": "Langdock", "linkup": "Linkup", "litellm": "LiteLLM",
        "lithosai": "LithosAI", "llmman": "llmman", "llmproxy": "LLM Proxy", "longcat": "LongCat",
        "manus": "Manus", "mimo": "Xiaomi MiMo", "minimax": "MiniMax", "mistral": "Mistral",
        "moonshot": "Moonshot / Kimi Open Platform", "morse": "Morse", "munito": "Munito", "muse": "Muse Code",
        "museai": "Muse (muse.ai)", "neuralwatt": "Neuralwatt", "notion": "Notion AI", "nous": "Nous Portal",
        "ollama": "Ollama", "openai": "OpenAI", "opencode": "OpenCode", "opencodego": "OpenCode Go",
        "opendesign": "OpenDesign", "openrouter": "OpenRouter", "parallel": "Parallel",
        "perplexity": "Perplexity", "pi": "Pi", "poe": "Poe", "qoder": "Qoder", "qwencloud": "Qwen Cloud",
        "raycast": "Raycast", "replicate": "Replicate", "sailresearch": "Sail Research", "sakana": "Sakana AI",
        "siliconflow": "SiliconFlow", "sofya": "Sofya", "soniox": "Soniox", "stepfun": "StepFun",
        "sub2api": "sub2api", "synthetic": "Synthetic", "t3chat": "T3 Chat", "tavily": "Tavily",
        "tinyapi": "TinyApi", "traecn": "Trae CN", "tripo": "Tripo", "trustedrouter": "TrustedRouter",
        "typesafe": "TypeSafe", "v0": "v0", "venice": "Venice", "vercel": "Vercel AI Gateway",
        "vertexai": "Vertex AI", "warp": "Warp", "wayfinder": "Wayfinder", "windsurf": "Windsurf",
        "workbuddy": "WorkBuddy", "xai": "xAI", "xapi": "X API", "xkiro": "xKiro", "zai": "z.ai / GLM",
        "zed": "Zed", "zenmux": "ZenMux", "zoommate": "ZoomMate",
    ]
}
