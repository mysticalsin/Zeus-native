import Foundation

extension BrainRequest {
    /// The request as a cloud model may see it: secrets hidden in the transcript, the screen and page text, the
    /// remembered facts and instructions in the system prompt, and the earlier exchanges. Screenshots are unchanged.
    /// The count says how many items were hidden; the values are gone from the returned request.
    public func egressScrubbed() -> (request: BrainRequest, hiddenCount: Int) {
        var hidden = 0
        func clean(_ text: String) -> String {
            let result = EgressScrubber.scrub(text)
            hidden += result.hiddenCount
            return result.text
        }
        func clean(_ text: String?) -> String? { text.map { clean($0) } }

        let tab = activeTab.map { tab in
            TabContext(
                url: clean(tab.url), title: clean(tab.title), selection: clean(tab.selection), text: clean(tab.text),
                controls: tab.controls?.map { clean($0) }, elementsState: tab.elementsState,
                elements: tab.elements?.map {
                    PageElement(index: $0.index, role: $0.role, text: clean($0.text), href: clean($0.href),
                                inViewport: $0.inViewport, options: $0.options?.map { clean($0) })
                },
                extract: clean(tab.extract))
        }
        let scrubbed = BrainRequest(
            turn: turn, transcript: clean(transcript), screenshots: screenshots, axSummary: clean(axSummary),
            activeTab: tab, history: history.map {
                Exchange(user: clean($0.user), assistant: clean($0.assistant), fromScreen: $0.fromScreen)
            },
            systemPrompt: clean(systemPrompt), deep: deep, firstTextBudget: firstTextBudget,
            carriesDrawImage: carriesDrawImage, screenReason: screenReason, maxTokens: maxTokens,
            carriesScreenContent: carriesScreenContent, isolated: isolated)
        return (scrubbed, hidden)
    }
}
