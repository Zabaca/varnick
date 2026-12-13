// Varnick kit v1, the examples the gallery draws (gallery.json lists the pieces; `make check-kit` fails a piece without one). Each is `<Name>Example`, drawn once in light and once
// in dark. They use this version's own pieces, never a layer's, so the gallery shows Varnick's piece even where a layer replaces it. Plain data, nothing fetched.
// A page never imports this file; it is free to change, since no page depends on it.
import React from "react";
import {
  Alert, AlertDescription, AlertTitle, Badge, BarChart, Button, Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle, Checklist, CopyButton, Dashboard,
  DashboardHeader, DeviceFrame, Grid, Icon, Legend, LineChart, Media, Meter, Page, Progress, ReplyForm, Row, SecretField, Separator, Slide, Sparkline, Stack, StackedBar, Stat, Step, Steps,
  Table, TableBody, TableCell, TableHead, TableHeader, TableRow, Tabs, TabsContent, TabsList, TabsTrigger, seriesColor,
} from "./index.jsx";

const months = ["Jun", "Jul", "Aug", "Sep", "Oct", "Nov"];
const values = [12, 18, 15, 24, 31, 38];

/* Shells. The deck's own bar and keys belong to a whole page, so only a slide is drawn. */
export const PageExample = () => (
  <Page style={{ padding: "8px 4px" }}>
    <h1>A reading page</h1>
    <p>One column of text with room to read. Cards, tables and charts sit in it as they do anywhere.</p>
    <h2>A section</h2>
    <p>The headings step down: the title, then a section, then a subsection.</p>
    <h3>A subsection</h3>
  </Page>
);
export const DashboardExample = () => (
  <Dashboard style={{ padding: 0 }}>
    <DashboardHeader title="Releases" description="Last six months"><Badge variant="success">Live</Badge></DashboardHeader>
    <Grid cols={2}>
      <Stat label="Installs" value="1,284" delta="+12%" tone="up" />
      <Stat label="Crashes" value="3" delta="-2" tone="up" />
    </Grid>
  </Dashboard>
);
export const DeckExample = () => (
  <Slide kicker="Decision" style={{ minHeight: 0, padding: "24px 20px", border: 0 }}>
    <h2>One slide of a deck</h2>
    <p className="k-lead">The deck moves with the arrow keys, reflows on a phone and prints a slide a page. Its bar and keys need a whole page, so only a slide is drawn here.</p>
  </Slide>
);

/* Layout */
const box = { background: "var(--fill)", borderRadius: 6, padding: "6px 10px" };
export const StackExample = () => <Stack><div style={box}>One</div><div style={box}>Two</div><div style={box}>Three</div></Stack>;
export const RowExample = () => <Row><div style={box}>One</div><div style={box}>Two</div><div style={box}>Three</div></Row>;
export const GridExample = () => <Grid cols={3}><div style={box}>One</div><div style={box}>Two</div><div style={box}>Three</div></Grid>;

/* Pieces */
export const CardExample = () => (
  <Card>
    <CardHeader><CardTitle>Release notes</CardTitle><CardDescription>What changed in 1.4</CardDescription></CardHeader>
    <CardContent>Faster search, a calmer launcher, and fewer surprises when a session reconnects.</CardContent>
    <CardFooter><Button size="sm">Read more</Button><Button size="sm" variant="outline">Later</Button></CardFooter>
  </Card>
);
export const BadgeExample = () => (
  <Row>
    <Badge>Default</Badge><Badge variant="secondary">Secondary</Badge><Badge variant="outline">Outline</Badge>
    <Badge variant="success">Success</Badge><Badge variant="warning">Warning</Badge><Badge variant="destructive">Failed</Badge>
  </Row>
);
export const AlertExample = () => (
  <Stack>
    <Alert><AlertTitle>Heads up</AlertTitle><AlertDescription>A plain callout for something worth knowing.</AlertDescription></Alert>
    <Alert variant="success"><AlertTitle>Saved</AlertTitle><AlertDescription>Everything is where you left it.</AlertDescription></Alert>
    <Alert variant="warning"><AlertTitle>Careful</AlertTitle><AlertDescription>This changes every page that uses it.</AlertDescription></Alert>
    <Alert variant="destructive"><AlertTitle>Could not send</AlertTitle><AlertDescription>The session is not running.</AlertDescription></Alert>
  </Stack>
);
export const TableExample = () => (
  <Table caption="Installs by month">
    <TableHeader><TableRow><TableHead>Month</TableHead><TableHead className="k-num">Installs</TableHead><TableHead>Status</TableHead></TableRow></TableHeader>
    <TableBody>
      {months.slice(3).map((m, i) => (
        <TableRow key={m}><TableCell>{m}</TableCell><TableCell className="k-num">{values[i + 3] * 40}</TableCell><TableCell><Badge variant={i === 2 ? "success" : "secondary"}>{i === 2 ? "Best" : "Steady"}</Badge></TableCell></TableRow>
      ))}
    </TableBody>
  </Table>
);
export const TabsExample = () => (
  <Tabs defaultValue="a">
    <TabsList><TabsTrigger value="a">Option A</TabsTrigger><TabsTrigger value="b">Option B</TabsTrigger><TabsTrigger value="c">Option C</TabsTrigger></TabsList>
    <TabsContent value="a">The first option, shown by default.</TabsContent>
    <TabsContent value="b">The second option.</TabsContent>
    <TabsContent value="c">The third option.</TabsContent>
  </Tabs>
);
export const ButtonExample = () => (
  <Row>
    <Button>Default</Button><Button variant="secondary">Secondary</Button><Button variant="outline">Outline</Button><Button variant="ghost">Ghost</Button>
    <Button variant="destructive">Delete</Button><Button size="sm">Small</Button><Button size="lg">Large</Button><Button size="icon" aria-label="Download"><Icon name="download" /></Button>
  </Row>
);
export const SeparatorExample = () => <Stack><span>Above</span><Separator /><span>Below</span></Stack>;
export const ProgressExample = () => <Stack><Progress value={72} label="Upload" /><Progress value={30} label="Review" /></Stack>;
export const StatExample = () => (
  <Grid cols={2}>
    <Stat label="Installs" value="1,284" delta="+12% this month" tone="up"><Sparkline values={values} /></Stat>
    <Stat label="Open issues" value="17" delta="+3 since Monday" tone="down" />
  </Grid>
);
export const StepsExample = () => (
  <Steps>
    <Step title="Ask">Say what the page should show.</Step>
    <Step title="Look">Watch it appear beside the session.</Step>
    <Step title="Keep">Say keep, and the piece is yours.</Step>
  </Steps>
);
export const DeviceFrameExample = () => (
  <Row style={{ alignItems: "flex-start", justifyContent: "center", gap: 20 }}>
    <div style={{ width: 150 }}><DeviceFrame kind="phone"><Card><CardHeader><CardTitle>Phone</CardTitle></CardHeader></Card></DeviceFrame></div>
    <div style={{ flex: "1 1 260px", minWidth: 220 }}><DeviceFrame kind="desktop" url="app.local"><Badge variant="success">Desktop</Badge></DeviceFrame></div>
  </Row>
);
export const MediaExample = () => (
  <div style={{ maxWidth: 320 }}>
    <Media caption="Opens large when pressed">
      <svg viewBox="0 0 320 160" role="img" aria-label="A drawing">
        <rect width="320" height="160" fill="var(--fill)" />
        <circle cx="90" cy="80" r="40" fill="var(--s1)" /><rect x="150" y="50" width="120" height="60" rx="8" fill="var(--s2)" />
      </svg>
    </Media>
  </div>
);
export const CopyButtonExample = () => <CopyButton text="bun ~/.claude/skills/scratch/freeze.ts page.html" />;
export const ChecklistExample = () => <Checklist name="gallery-example" items={["Read the catalogs", "Build from the pieces", "Say where it went"]} />;
// The gallery's own: a reply form here sends nothing, so pressing its button must not reach the document-level handler that posts to the session.
export const ReplyFormExample = () => (
  <div onSubmit={(e) => { e.preventDefault(); e.stopPropagation(); }}>
    <ReplyForm placeholder="Your words to the session" />
    <p className="k-small k-muted" style={{ marginTop: 6 }}>Drawn here, it sends nothing.</p>
  </div>
);
// The gallery's own: this one is the real field, so it says where a value typed here would go.
export const SecretFieldExample = () => (
  <div>
    <SecretField dest="keychain:gallery-example" />
    <p className="k-small k-muted" style={{ marginTop: 6 }}>Drawn here, it is live: a value stored in it goes to the Keychain as gallery-example.</p>
  </div>
);

/* Charts */
export const BarChartExample = () => <BarChart title="Installs by month" data={months.map((label, i) => ({ label, value: values[i] * 40 }))} height={200} />;
export const LineChartExample = () => <LineChart title="Installs and crashes" labels={months} series={[{ name: "Installs", values }, { name: "Crashes", values: [4, 3, 5, 2, 3, 1] }]} height={200} />;
export const SparklineExample = () => <Row><Sparkline values={values} /><Sparkline values={[9, 7, 8, 4, 5, 2]} color={seriesColor(1)} label="Falling" /></Row>;
export const MeterExample = () => <Row><Meter value={71} label="Done" /><Meter value={38} label="Used" color={seriesColor(2)} size={104} /></Row>;
export const StackedBarExample = () => (
  <StackedBar title="Sessions by project" keys={[{ name: "Claude" }, { name: "Shell" }, { name: "App" }]} rows={[{ label: "Home", parts: [12, 5, 3] }, { label: "Site", parts: [8, 9, 1] }, { label: "Docs", parts: [4, 2, 6] }]} />
);
export const seriesColorExample = () => (
  <Stack>
    <Row>{[0, 1, 2, 3, 4].map((i) => <span key={i} style={{ width: 34, height: 22, borderRadius: 4, background: seriesColor(i) }} title={`series ${i + 1}`} />)}</Row>
    <Legend keys={[{ name: "--s1" }, { name: "--s2" }, { name: "--s3" }, { name: "--s4" }, { name: "--s5" }]} />
  </Stack>
);

/* Icons */
export const IconExample = () => (
  <Row style={{ gap: 14 }}>{["check", "x", "arrow", "copy", "info", "alert", "clock", "download"].map((name) => <span key={name} title={name} style={{ display: "inline-flex", flexDirection: "column", alignItems: "center", gap: 4 }}><Icon name={name} /><span className="k-small k-muted">{name}</span></span>)}</Row>
);
