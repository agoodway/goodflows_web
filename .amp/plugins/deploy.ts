import type { PluginAPI } from '@ampcode/plugin'

const prompts = {
  'deploy-main': {
    title: 'Deploy main',
    description: 'Deploy origin/main to the Fly app goodflows.',
    prompt: 'Use the deploying-goodflows skill to deploy origin/main to Fly. First tell me which commit is live and whether main has app changes since then; if it has none, stop and ask before deploying the same code again.',
  },
  'deploy-status': {
    title: 'Check live release',
    description: 'Report which commit is live on Fly and what main would add.',
    prompt: 'Use the deploying-goodflows skill to check which commit is live on the Fly app goodflows and list the app changes on origin/main that are not deployed yet. Do not deploy.',
  },
  'deploy-rollback': {
    title: 'Roll back',
    description: 'Roll the Fly app goodflows back to an earlier release.',
    prompt: 'Use the deploying-goodflows skill to roll the Fly app goodflows back. List the recent releases with their commits, recommend the last good one, and ask me to confirm the target before redeploying it.',
  },
}

export default function (amp: PluginAPI) {
  for (const [id, { title, description, prompt }] of Object.entries(prompts)) {
    amp.registerCommand(id, { title, category: 'Fly', description }, async (ctx) => {
      if (!ctx.thread) {
        await ctx.ui.notify('Start a thread first, then run this command again.')
        return
      }
      await ctx.thread.append([{ type: 'user-message', content: prompt }])
    })
  }
}
