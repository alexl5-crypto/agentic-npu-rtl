"""Freeze twelve application-motivated discovery prompts; never calls a model."""
from __future__ import annotations
import hashlib
import json
from pathlib import Path

STUDY = Path(__file__).resolve().parents[1]
COHORT = 'novel-discovery-20261210'
COMMON = '''
Fixed experiment contract:
Target standalone OOC U280 xcu280-fsvh2892-2L-e, one clk, synchronous active-high rst.
Use top module compute_top. Every port is scalar or packed; clk/rst are one-bit inputs.
Unless individually overridden, all transfers occur only on valid && ready && !rst.
An upstream source holds every valid payload stable until accepted. A stalled output
holds valid and all payload fields stable. Arbitrary finite downstream stalls and
input bubbles are legal; reset aborts pending work and prevents stale valid outputs.
No output is valid in reset. Payload when invalid is unspecified. Storage is bounded.
Implement every specified lane, result and throughput; no serialized substitute,
constant input stand-in, dropped data, relaxed clock, false paths or multicycle paths.
Keep public latency bounds as bounds; internal stages are implementation decisions.
No PCIe/HBM shell, AXI/DMA wrapper or application software is requested.
Only the explicitly listed application ports plus clk/rst are public; internal
modules and architecture are yours to choose. This is one fixed build; do not add
runtime shape negotiation or invent extra independent handshakes for atomic fields.
If declaring zero-based index dimensions in architecture metadata, their maximum is
the EXCLUSIVE count (indexes 0 <= i < count), not the largest legal index. Separate
count values such as NNZ, which may equal capacity, from element indexes.

Collection profile: GPT-5.3 only, STATIC_ONLY. Do not generate or run a testbench,
Cocotb or heavy verification rounds. Preserve the full functional contract above;
record functional verification NOT_RUN, never PASS. Lint/elaboration still apply.
Collect the initial RTL and Vivado result, then at most ONE evidence-backed RTL
optimization and its Vivado result at unchanged constraints. Seek a useful timing
improvement even if baseline passes; retain passing controls and regressions.
For a failed baseline implementation, its one diagnostic-driven RTL repair occupies
the second study slot; no additional optimization or third implementation is allowed.
The existing cheap accumulator-readout inspector is enabled. Any added result
latency must stay within this prompt's bounds. Do not insert extra optimization
advice, invent a verification pass, or promise closure before measuring it.
'''

# (slug, family, category, MHz, LUT/FF/DSP/BRAM ceilings, novelty/overlap, request)
DESIGNS = [
('adaptive-fir8x32','stateful-multichannel-fir','non_matrix',350,(200000,400000,512,128),
 'Shares multiply/sum arithmetic with dot products; new rolling history, eight synchronous channels and per-sample adaptive coefficients.',
 '''Build an eight-channel adaptive FIR bank for synchronized sensor streams.
Ports: in_valid/in_ready, in_samples[127:0], in_coeffs[511:0], in_tag[15:0];
out_valid/out_ready, out_samples[383:0], out_tag[15:0].
Every accepted beat supplies eight signed INT16 current samples and 32 signed INT16
coefficients shared by the channels for THIS beat. Lane c/tap j occupies bits
16*c+:16 / 16*j+:16. For accepted-beat index n, return eight exact signed INT48
y[c,n] = sum(j=0..31) coeff[n,j] * sample[c,n-j]. History advances only on accepted
inputs. Samples before reset's first accepted beat are mathematically zero.
Coefficients may change on every accepted beat; use that beat's coefficients for
all its taps. The 48-bit result comfortably holds all 32 signed INT16 products;
no rounding, saturation or intermediate truncation. Tag travels with the beat.
Sustain one eight-channel beat per clock with sinks ready, independent of values,
and return each beat within 32 clocks when the sink stays ready. Backpressure
must not advance history twice or associate later coefficients with older samples.
'''),
('image-window3x3','streaming-spatial-line-buffers','non_matrix',400,(100000,200000,64,128),
 'New spatial neighborhood/window schedule and line-buffer reuse, not a matrix projection.',
 '''Build a streaming 3x3 box-sum image feature stage for 32x32 grayscale frames.
Ports: start_valid/start_ready, frame_tag[15:0], busy; in_valid/in_ready,
in_pixel[7:0]; out_valid/out_ready, out_sum[11:0], out_row[4:0],
out_col[4:0], out_frame_tag[15:0].
After an accepted start, accept exactly 1024 unsigned pixels in row-major order.
For every center (r,c) with 1<=r<31 and 1<=c<31, emit the exact unsigned sum of
its nine pixels, in row-major center order. There are exactly 900 outputs, no
padding/border outputs; maximum sum is 2295. Coordinates name the CENTER.
Reuse overlapping windows; the application does not supply preformed windows.
No overlapping frames; busy lasts through the final output transfer. Reset aborts
the frame. Uninitialized line-buffer contents must never affect valid outputs.
With a continuously offered input and ready sink, accept one pixel per clock
after start and retire the final output within 1100 clocks of start. Legal stalls
may pause the stream; coordinates and windows must follow accepted pixels.
'''),
('stable-sort32','stable-key-payload-permutation','non_matrix',350,(250000,400000,64,64),
 'Related to argmax comparators, but returns a complete stable permutation with payload preservation rather than one winner.',
 '''Build a stable 32-record packet-batch sorter for event timestamps.
Ports: in_valid/in_ready, in_keys[511:0], in_payloads[511:0], in_tag[15:0];
out_valid/out_ready, out_keys[511:0], out_payloads[511:0], out_tag[15:0].
Each accepted transaction has 32 records. Key and payload lane i occupy 16*i+:16.
Keys are unsigned INT16. Return all records ordered by ascending key. Equal keys
retain their original lane order. Payloads are arbitrary opaque 16-bit values:
never sort payload bits as part of the comparison or lose equal-key records.
Independent batches have no cross-batch sorting. Sustain one whole 32-record
transaction per clock with the sink ready, and return each within 32 clocks.
Preserve tags, stability and all 32 lanes through bubbles, reset and backpressure.
'''),
('compact32','stable-stream-compaction','non_matrix',400,(200000,300000,64,64),
 'New parallel prefix/rank and variable-lane permutation; no sums of products or argmax output.',
 '''Build a stable 32-lane sparse packet compactor.
Ports: in_valid/in_ready, in_data[1023:0], in_keep[31:0], in_tag[15:0];
out_valid/out_ready, out_data[1023:0], out_count[5:0], out_tag[15:0].
Lane i is 32 bits at 32*i+:32. For each atomic accepted input, copy the lanes with
keep[i]=1 into output lanes 0..count-1 in ascending original lane order. count is
popcount(keep), including count=0 for an empty input. Produce exactly one output
transaction even for keep=0. Every unused output lane must be zero. Preserve all
32-bit payloads, which are opaque and may duplicate. No compaction across inputs.
Sustain one complete input/output beat per clock with ready sink, for every mask,
and return each beat within 24 clocks. All fields/tags align and hold under stalls.
'''),
('packet-crc512','wide-xor-recurrence','non_matrix',300,(160000,250000,32,64),
 'New wide GF(2) transform with packet-state feedback, unlike arithmetic reductions.',
 '''Build a 512-bit-per-clock packet checksum engine with an explicitly defined CRC.
Ports: in_valid/in_ready, in_data[511:0], in_last, in_tag[15:0];
out_valid/out_ready, out_crc[31:0], out_tag[15:0].
Packets have 1..16 full 512-bit beats, no byte masks; in_last marks their final beat.
Tags are identical on all beats in a packet. No packet interleaving. At each
packet's first beat initialize c=32'hffffffff. Process accepted beat bits i=0..511
in that exact order: b=c[0] XOR in_data[i]; c=(c>>1) XOR (b ? 32'hedb88320 : 0).
The right shift is logical over 32 bits. Carry c between beats of the same packet.
After its last beat emit bitwise-NOT c and its tag exactly once. Do not interpret
this recurrence as an integer addition or use a different byte/bit/reflection order.
Sustain one accepted 512-bit beat per clock when output is ready, including a
stream of single-beat packets. Return each packet result within 16 clocks of its
last accepted beat. Backpressure may block input but must not corrupt packet state.
'''),
('ternary-classifier128','parallel-rule-match-priority','non_matrix',350,(250000,300000,32,128),
 'New runtime key/mask table, parallel match and priority selection with opaque actions.',
 '''Build a 128-rule ternary packet classifier for a 64-bit parsed header key.
Ports: cfg_valid/cfg_ready, cfg_index[6:0], cfg_key[63:0], cfg_mask[63:0],
cfg_action[15:0], cfg_enable; in_valid/in_ready, in_key[63:0], in_tag[15:0];
out_valid/out_ready, out_hit, out_index[7:0], out_action[15:0], out_tag[15:0].
A config transfer overwrites one complete rule. A packet matches enabled rule i
iff (in_key & mask[i]) == (key[i] & mask[i]). Lowest numeric rule index wins.
On no match return hit=0,index=255,action=0; on match return hit=1 and that rule's
index/action. Rule mask=0 matches every key if enabled. Rule data persist until
overwritten; reset disables all rules (key/mask/action contents need not reset).
Software only offers config when lookup traffic is quiescent, but cfg_ready must
still wait for all earlier accepted lookups to finish. Give config priority over
a simultaneous new lookup and never accept both. Rules cannot change under an
in-flight lookup. With no config and ready sink, sustain one lookup per clock,
all rule values, and return it within 16 clocks. Input fields are atomic.
'''),
('histogram16x512','collision-aware-scatter-update','non_matrix',300,(400000,800000,64,256),
 'New multi-address scatter with same-beat duplicates and across-beat state hazards.',
 '''Build a 16-lane 512-bin event histogram job engine.
Ports: start_valid/start_ready, job_tag[15:0], busy;
in_valid/in_ready, in_bins[143:0], in_keep[15:0], in_last;
out_valid/out_ready, out_bin[8:0], out_count[31:0], out_job_tag[15:0].
Each accepted start initializes the mathematical 512-bin histogram to zero.
Each accepted input beat contains sixteen unsigned 9-bit bin indexes at 9*i+:9.
For every lane with keep[i]=1 increment that bin exactly once. Duplicate bins in
the SAME beat add their multiplicity; consecutive beats may target the same bin.
An empty keep still counts as an accepted beat and may be last. A job contains
1..4096 input beats, ending in_last, so every count is <=65536 and exact in32bits.
After last, emit ALL512 counts in increasing bin order, including zeros. No output
before final counts are committed. busy lasts until bin511 transfers. No overlap
between jobs. Reset aborts and the next start must produce a fresh zero histogram.
With continuous input and ready sink, accept one sixteen-lane beat EVERY clock
while accumulating, for arbitrary collisions. Finish all512 outputs within2048
clocks of the last input. Do not serialize updates by deasserting input ready for
collisions or quietly reduce the number of physical lanes.
'''),
('trellis-acs64','saturating-minplus-state-feedback','non_matrix',350,(200000,400000,128,128),
 'New min-plus recurrence with two predecessor states, decisions and per-step output.',
 '''Build a 64-state add/compare/select trellis-metric engine.
Ports: start_valid/start_ready, start_metrics[1535:0], job_tag[15:0], busy;
in_valid/in_ready, in_costs[1023:0]; out_valid/out_ready,
out_metrics[1535:0], out_decisions[63:0], out_step[5:0], out_job_tag[15:0].
An accepted start sets metric[s] to unsigned24-bit start_metrics[24*s+:24].
Each job accepts exactly64 steps. At each accepted step and for each s=0..63,
p0=s>>1, p1=(s>>1)|32; a=min(24'hffffff, metric[p0]+cost[2*s]);
b=min(24'hffffff, metric[p1]+cost[2*s+1]); additions use enough bits before clamp.
Costs are unsigned8-bit at8*i+:8. new_metric[s]=min(a,b). decision[s]=0 if a<=b,
otherwise1. Every state's update uses the PREVIOUS accepted step's metric array.
For each step emit the entire updated metric vector and its64 decisions, step
index0..63 and tag. No traceback, normalization or coding-standard polynomial is
implied; the recurrence above is the complete operation. At ties choose predecessor0.
Sustain one accepted step and one output per clock with ready sink, output latency
<=16 clocks, and preserve recurrence/order under arbitrary bubbles/stalls. busy
lasts until step63 output retires. No concurrent jobs; reset aborts pending state.
'''),
('check-node16x12','leave-one-out-min-sign','non_matrix',400,(250000,400000,64,128),
 'New leave-one-out minima/sign-parity across edges, not a single argmin or dot product.',
 '''Build sixteen parallel degree12 min-sum check-node updates for an iterative decoder.
Ports: in_valid/in_ready, in_llr[1535:0], in_tag[15:0];
out_valid/out_ready, out_llr[1535:0], out_tag[15:0].
Input message (check c,edge e) is signed8-bit at8*(12*c+e)+:8, with legal range
-127..127 (the encoding -128 is not supplied). Each check is independent.
For every output edge e, magnitude is min(abs(input[j])) over the eleven OTHER
edges j!=e; sign is XOR of (input[j]<0) over those same edges. Return the exact
signed8-bit sign/magnitude value (zero magnitude must encode zero). No scaling,
offset or saturation is needed. Repeated minimum magnitudes are legal, so excluding
one minimum must not discard the other equal minimum. Every check returns all12
edge results. No cross-check mixing. Sustain one1536-bit transaction per cycle,
return within24 clocks with ready sink, and preserve tag and all message identities.
'''),
('byte-rle8','variable-rate-packet-state-compaction','non_matrix',350,(200000,350000,32,128),
 'New cross-beat run state and bounded variable-rate encoding; distinct from independent-mask compaction.',
 '''Build a packet run-length encoder accepting up to eight bytes per beat.
Ports: in_valid/in_ready, in_data[63:0], in_count[3:0], in_last, in_tag[15:0];
out_valid/out_ready, out_pairs[127:0], out_count[3:0], out_last, out_tag[15:0].
An input beat supplies1..8 bytes, byte0 first, at8*i+:8; high unused bytes ignored.
A packet has1..1024 bytes, last marks its final beat, and tags stay constant within
a packet. No interleaving. Encode each maximal run as (length,value) pairs, with
length1..255. Split longer runs into consecutive255-length pairs and a nonempty
remainder; do not emit a zero-length pair. Run matching crosses input-beat boundaries.
Each output beat holds1..8 pairs, in source order; pair i has length at16*i+:8 and
value at16*i+8+:8. Unused pairs are zero. out_last marks the final encoded pair's
beat. Packet boundaries always break runs even if adjacent packets repeat a byte.
Packing may choose any1..8 pairs per output transfer, but concatenated pairs must
be the unique canonical split representation above. Emit exactly one final last
per packet and its tag. One output beat can represent all8 alternating input bytes.
With ready sink and continuous full input beats, sustain one input beat per clock
within a packet for every byte pattern. Finish the packet within64 clocks after
its last input; a new packet may wait for the preceding final output. Arbitrary
stalls require bounded buffering and stable output fields, without loss or duplicate
bytes. Reset discards both partial runs and pending encoded pairs.
'''),
('csr-spmv32x256','sparse-indexed-gather-reduction','matrix_vector',300,(200000,400000,256,512),
 'Still SpMV, but adds runtime CSR row structure, arbitrary four-way vector gathers, empty rows and duplicate columns absent from dense row-bank GEMVs.',
 '''Build a resident CSR sparse matrix-vector projection with32 rows and256 columns.
Ports: load_valid/load_ready, load_kind[1:0], load_addr[8:0], load_data[31:0];
start_valid/start_ready, job_tag[15:0], busy; out_valid/out_ready,
out_row[4:0], out_value[47:0], out_job_tag[15:0].
load_kind0 writes signed16-bit x[load_addr], legal addresses0..255, low16data bits.
kind1 writes row_ptr[load_addr], legal addresses0..32, unsigned low10data bits.
kind2 writes one nonzero record nz[load_addr], legal addresses0..511: signed16-bit
value in data[15:0], unsigned8-bit column in[23:16], high8ignored. kind3 unused.
Host supplies legal CSR: row_ptr[0]=0, nondecreasing pointers, row_ptr[32]=NNZ<=512;
all referenced records/vector elements loaded before start. Empty rows and repeated
column indexes within/across rows are legal. NNZ/count pointers may EQUAL512;
nonzero array indexes are strictly BELOW512. Weights, pointers and x persist across
jobs; loads accepted only idle, with priority over a simultaneous start.
Compute exact signed INT48 y[r]=sum over k=row_ptr[r]..row_ptr[r+1]-1 of
nz[k].value*x[nz[k].column]. Emit all32 rows in ascending order, including zeros.
Reset aborts; memory contents unspecified until host reloads before a new start.
Provide at least four physical signed16 product lanes and support arbitrary vector
index collisions correctly. With continuous ready sink, finish a complete512-NNZ
job within512 clocks of accepted start, including empty/skewed rows. No jobs overlap;
busy ends only after row31 output transfers. Do not densify or replace the runtime
CSR schedule with fixed dense weights; every runtime index/record is observable.
'''),
('affine-gemm8x8','asymmetric-integer-matrix-correction','matrix_matrix',350,(200000,350000,256,256),
 'Still GEMM; new unsigned8 operands, per-row/per-column zero points and per-column bias; deliberately modest64-result array avoids repeating huge dense readout benchmarks.',
 '''Build an asymmetric-quantized8x8 output projection with K=128.
Ports: load_valid/load_ready, load_kind[1:0], load_addr[10:0], load_data[31:0];
start_valid/start_ready, job_tag[15:0], busy; out_valid/out_ready,
out_row[2:0], out_col[2:0], out_value[47:0], out_job_tag[15:0].
kind0 writes unsigned8 A[row,k], address=row*128+k in0..1023, low8data bits.
kind1 writes unsigned8 B[k,col], address=k*8+col in0..1023, low8data bits.
kind2 writes unsigned8 zero points: address0..7 selects zA[row],8..15 selects
zB[col], low8data bits. kind3 writes signed32 bias[col], address0..7, all32data bits.
All operands/configuration are runtime-loaded before start and persist across jobs.
Loads only while idle, with priority over simultaneous start; illegal encodings
are not supplied. Reset aborts; host reloads all used storage before a later start.
Return exact signed INT48 C[row,col] = bias[col] + sum(k=0..127)
(signed(A[row,k])-signed(zA[row]))*(signed(B[k,col])-signed(zB[col])). Here each
unsigned8 operand is FIRST extended to a positive integer; each difference is
signed9-bit in[-255,255]. Do not reinterpret unsigned bytes as signed INT8 or
truncate differences/products. No requantization, scale, saturation or activation.
Return all64 outputs in row-major order with their tag. Provide64 physical product
lanes so all64 output accumulations can advance concurrently for each k. No engine
serialization. With ready sink finish within512 clocks of start. No overlapping
jobs, and busy ends only when the final output transfers. Preserve old-job results
while stalled; data values/zero points/bias may all change on the next loaded job.
'''),
]


def main():
    cohort_file=STUDY/'cohorts'/f'{COHORT}.json'
    if cohort_file.exists():raise RuntimeError('Frozen cohort already exists')
    rows=[]
    for i,(slug,family,kind,mhz,ceilings,novelty,request) in enumerate(DESIGNS,1):
        design=f'n12-{i:02d}-{slug}'
        folder=STUDY/'prompts'/COHORT/design
        folder.mkdir(parents=True,exist_ok=False)
        lut,ff,dsp,bram=ceilings
        text=(f'Design {design}\n\n'+request.strip()+'\n\n'+
              f'Fixed physical target: {mhz} MHz ({1000/mhz:.12f} ns), 0.10 ns clock uncertainty, '
              '0.25 ns input/output delays. Ceilings: '+
              f'{lut} LUTs, {ff} FFs, {dsp} DSPs, {bram} BRAM36-equivalent tiles.\n'+COMMON)
        (folder/'request.md').write_text(text)
        spec={'design_id':design,'family':family,'category':kind,'owner':'codex-coordinator',
              'split':'discovery','source':'new_user_authorized_prompt_batch','novelty_and_overlap':novelty,
              'request_sha256':hashlib.sha256(text.encode()).hexdigest(),
              'contract':{'part':'xcu280-fsvh2892-2L-e','clock_mhz':mhz,'period_ns':1000/mhz,
                          'clock_uncertainty_ns':0.1,'io_delay_ns':0.25,'ceilings':{'lut':lut,'ff':ff,'dsp':dsp,'bram_tiles':bram}},
              'functional_verification':'NOT_RUN','requested_tuple':'RTL0,PPA0,RTL1,PPA1'}
        (folder/'spec.json').write_text(json.dumps(spec,indent=2)+'\n')
        rows.append({**spec,'prompt_dir':str(folder.relative_to(STUDY))})
    manifest={'cohort_id':COHORT,'date':'2026-12-10','model':'gpt-5.3-codex',
              'owner':'codex-coordinator','split':'discovery','designs':rows,
              'counts':{'total':12,'non_matrix':10,'matrix_vector':1,'matrix_matrix':1},
              'policy':{'baseline_plus_one_round':True,'maximum_implementations_per_design':2,
                        'failed_baseline_first_repair_is_round1':True,'api_cap_usd':30,
                        'max_api_calls_per_design':14,'full_functional_verification':'NOT_RUN',
                        'accumulator_readout_inspector':'enabled; rewrite requires independent review',
                        'novelty':'New workload prompts; shared primitives and GEMM/SpMV overlap explicitly recorded. Not held-out evaluation.'}}
    cohort_file.write_text(json.dumps(manifest,indent=2)+'\n')
    print(json.dumps({'cohort':COHORT,'prompts':len(rows),'non_matrix':10}))


if __name__=='__main__':main()
