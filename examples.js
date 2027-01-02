'use strict';

// Fixed examples only. Each action replaces the whole composer. No provider calls.
const examples = [
  {
    app:'slack', name:'Weekly update', channel:'# launch-week', sender:'Maya Chen',
    message:'Can you give me a line for Friday’s leadership update? I’d love to show how much signups grew this week.',
    selection:'We had 240 signups last week and 312 this week. Calculate the percentage increase and write a short update for the leadership team.',
    codex:'Weekly signups rose 30%, from 240 to 312.',
    claude:'Weekly signups grew by 30%, from 240 to 312. That’s 72 more signups than last week.',
    skills:{
      'Analyze Metrics':'312 signups this week, up 72 (+30%) from 240 last week. That’s a gain of roughly 10 signups per day.',
      'Executive Summary':'Signups grew 30% week over week, reaching 312.',
      'Draft a Response':'Hey Maya, signups rose 30% this week. We went from 240 to 312, an increase of 72.',
      'Translate to Spanish':'La semana pasada tuvimos 240 registros y esta semana, 312. Calcula el aumento porcentual y escribe una breve actualización para el equipo directivo.'
    }
  },
  {
    app:'slack', name:'Query data', channel:'# growth', sender:'Maya Chen',
    message:'The monthly upgrade report is ready. Which region drove the increase?',
    report:true,
    selection:'How many customers upgraded to a paid plan in May? Compare that with April and break down the change by region.',
    codex:'Upgrades grew 20%, from 400 in April to 480 in May. The Americas added 50, Europe added 20 and Asia Pacific added 10.',
    claude:'480 customers upgraded in May, up 80 from April. The Americas led with 50 more upgrades, followed by Europe (+20) and Asia Pacific (+10).',
    skills:{
      'Query Data':'May · 480 upgrades, up 20% from 400 in April.\nAmericas · 250 (+50)\nEurope · 140 (+20)\nAsia Pacific · 90 (+10)',
      'Analyze Metrics':'The Americas accounted for 62.5% of the 80 extra upgrades. Europe contributed 25% and Asia Pacific 12.5%.',
      'Executive Summary':'Paid upgrades rose 20% in May. The Americas accounted for nearly two thirds of the growth.',
      'Draft a Response':'Maya, the Americas drove the increase with 50 of the 80 extra upgrades. Europe added 20 and Asia Pacific added 10, bringing us to 480 in May.'
    }
  },
  {
    app:'whatsapp', name:'Split dinner', channel:'Dinner crew', sender:'Noa',
    message:'Thanks for picking up the bill last night! How much do we each owe you with the tip?',
    selection:'I covered the $126 dinner bill. How much does each person owe if we add a 20% tip and split it between four people?',
    codex:'It’s $37.80 each, including the 20% tip.',
    claude:'With the tip, it came to $151.20 for the four of us. That’s $37.80 each.',
    skills:{
      'Split the Bill':'$126 dinner + $25.20 tip = $151.20 total. $37.80 per person.',
      'Draft a Response':'Thanks for coming, everyone! Dinner came to $37.80 each with tip. No rush on paying me back.',
      'Translate to Spanish':'Pagué los 126 dólares de la cena. ¿Cuánto le toca a cada persona si dejamos un 20% de propina y dividimos la cuenta entre cuatro?',
      'Refine Text':'Dinner was $126 before tip. How much does each of us owe if we add a 20% tip and split it four ways?'
    }
  },
  {
    app:'notes', name:'Meeting summary', channel:'Launch review', sender:'Tuesday · 9:30 AM',
    message:'Decisions and owners for anyone who missed the call.',
    selection:'Summarize our decision and next steps. We agreed to launch on Friday. Maya will test mobile signup by noon Thursday. Leo will update the help page before launch.',
    codex:'Launch Friday. Maya will test mobile signup by Thursday noon. Leo will update the help page before Friday.',
    claude:'We’re launching Friday. Maya will test mobile signup by noon on Thursday, and Leo will update the help page before launch.',
    skills:{
      'Meeting Summary':'Decision · Launch on Friday.\nMaya · Test mobile signup by Thursday noon.\nLeo · Update the help page before Friday.',
      'Executive Summary':'We agreed to launch Friday. Mobile testing and the help page update are the two remaining tasks.',
      'Draft a Response':'Thanks for joining! We’re set for Friday. Maya, please test mobile signup by noon Thursday. Leo, please update the help page before launch.',
      'Refine Text':'We agreed to launch on Friday. Maya will test mobile signup by noon Thursday, and Leo will update the help page before launch.'
    }
  },
  {
    app:'slack', name:'Refine a reply', channel:'Direct message', sender:'Sam Park',
    message:'I’m still finishing the report. Would it be okay if I sent it over tomorrow morning?',
    selection:'help me say this kindly. i get that you’re busy but we really need the revenue numbers today or we’ll miss the board deadline. can you pls send just that part by 4?',
    codex:'I know you’re busy. Could you send just the revenue numbers by 4 today? We need them for the board deadline. Tomorrow works for the rest.',
    claude:'Tomorrow morning works for the full report. Could you send the revenue numbers by 4 today so we can meet the board deadline? Thanks, Sam.',
    skills:{
      'Refine Text':'Thanks for the heads-up, Sam. Tomorrow works for the report. Could you send just the revenue numbers by 4 today? That’ll help us meet the board deadline.',
      'Draft a Response':'Of course, Sam. The only piece I need today is the revenue numbers for the board. Can you get those to me by 4?',
      'Make It Shorter':'Can you send just the revenue numbers by 4 today for the board? Tomorrow works for the rest.',
      'Translate to Spanish':'Gracias por avisarme, Sam. ¿Podrías enviarme las cifras de ingresos antes de las cuatro de hoy para la junta? El resto del informe puede esperar hasta mañana.'
    }
  },
  {
    app:'notes', name:'Pitch an idea', channel:'Product ideas', sender:'Customer interviews',
    message:'Three readers lost their place in long reports this week.',
    selection:'Turn this into a short proposal. Let readers bookmark a paragraph and jump back to it when they reopen a report. Start on desktop. How would we know it works?',
    codex:'Test paragraph bookmarks on desktop. Compare how long returning readers take to find their place with and without a bookmark.',
    claude:'Help readers pick up where they left off. Try bookmarks on desktop and measure how quickly people resume reading.',
    skills:{
      'Product Brief':'Problem · Readers lose their place.\nExperiment · Test paragraph bookmarks on desktop.\nMeasure · Time to resume reading after reopening a report.',
      'Executive Summary':'Pilot paragraph bookmarks on desktop. Keep them if readers resume reading faster after reopening a report.',
      'Analyze Metrics':'Compare the median time from reopening a report to resuming at the last paragraph. Randomly offer bookmarks to half of desktop readers.',
      'Make It Shorter':'Test desktop bookmarks. Do they help readers find their place faster when they reopen a report?'
    }
  },
  {
    app:'slack', name:'Review a PR', channel:'# engineering', sender:'Sam Park',
    message:'Sample PR #42 · Hide archived tasks\n+ tasks.filter(task => !task.archived)',
    selection:'Review the change in PR #42. What will users see in the task list, and which edge case should I check before I approve it?',
    codex:'Archived tasks disappear from the list. Test a task with no archived flag. The filter keeps it visible.',
    claude:'Users will see active tasks only. Check older tasks that have no archived field, since those will still appear.',
    skills:{
      'Analyze GitHub PR':'PR #42 hides archived tasks. Confirm older records should stay visible when the flag is missing, and test the empty state when all tasks are archived.',
      'Explain Code':'The filter creates a new list. It keeps tasks whose archived flag is false or missing and leaves the original list untouched.',
      'Draft a Response':'Sam, this hides archived tasks as expected. Could you add a test for older tasks without an archived flag before I approve?',
      'Executive Summary':'PR #42 removes archived items from view. Older tasks without an archive flag remain visible.'
    }
  }
];
