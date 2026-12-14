// Convert MotoSema-derived ELSPRD01 extracts to recorded limits only.
// g++ -std=c++17 -O3 compact_recorded.cpp -o compact_recorded
// compact_recorded input.elspeeds output.elspeeds
//
// Simply removing zero records lets a neighbouring road set a limit on
// the unknown street. Instead, eliminate any tagged record the removed
// record could veto, propagating the veto between *different* speeds.
// Retain original geometry exactly, without rounding or inventing speeds.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <vector>
using namespace std;

struct Header { char magic[8]; uint32_t date, count; };
struct Cell { uint32_t key, index; };
struct Segment { int16_t x,y,u,v; uint16_t forward, reverse; };
static_assert(sizeof(Header)==16 && sizeof(Cell)==8 && sizeof(Segment)==12);

void check(bool ok) { if (!ok) throw runtime_error("Invalid source, unsupported format or I/O error"); }

struct Box {
    double cx, cy, x, y, half;
    bool discard;
    explicit Box(const Segment &r, double scale) {
        constexpr double lat = 0.111195;
        cx = (r.x + r.u) * scale / 2;
        cy = (r.y + r.v) * lat / 2;
        const double dx = (r.u - r.x) * scale, dy = (r.v - r.y) * lat;
        const double length = hypot(dx, dy);
        x = length ? dx / length : 1;
        y = length ? dy / length : 0;
        half = 0.5 * length;
        discard = !r.forward;
    }
    bool overlaps(const Box &other) const {
        // A sample has to be inside both 7 m half-width rectangles
        // and within 20 degrees of each road. Project onto all four
        // separating axes. Allow for latitude variation within a US tile.
        const double dot = abs(x*other.x + y*other.y);
        if (dot < 0.765) return false; // slightly wider than +/-40 degrees
        const double cross = abs(x*other.y - y*other.x);
        const double dx = cx-other.cx, dy = cy-other.cy;
        constexpr double width = 7.03, margin = 0.25;
        return abs(dx*x + dy*y) <= half + other.half*dot + width*cross + margin
            && abs(dx*y - dy*x) <= width + other.half*cross + width*dot + margin
            && abs(dx*other.x + dy*other.y) <= other.half + half*dot + width*cross + margin
            && abs(dx*other.y - dy*other.x) <= width + half*cross + width*dot + margin;
    }
};

int main(int argc, char** argv) try {
    check(argc == 3 && strcmp(argv[1], argv[2]) != 0);
    const uint16_t little = 1;
    check(*reinterpret_cast<const unsigned char*>(&little) == 1);
    ifstream input(argv[1], ios::binary | ios::ate);
    const auto bytes = input.tellg();
    check(bytes >= 36 && bytes <= 268435456);
    input.seekg(0);
    Header h{};
    check(bool(input.read(reinterpret_cast<char*>(&h), sizeof h)));
    check(!memcmp(h.magic, "ELSPRD01", 8) && h.date >= 20000101 && h.date <= 29991231);
    check(h.count > 0 && h.count <= 2500000);
    const int64_t payload = int64_t(bytes) - 16 - 8 * h.count;
    check(payload >= 12 * h.count && !(payload % 12));
    vector<Cell> cells(h.count), directory;
    check(bool(input.read(reinterpret_cast<char*>(cells.data()), 8 * h.count)));
    check(cells.front().index == 0);
    cells.push_back({2592000000u, uint32_t(payload / 12)});
    vector<Segment> kept, records;
    vector<Box> boxes;
    vector<size_t> veto, known;
    uint64_t blank = 0;
    for (size_t i=0; i<h.count; ++i) {
        const Cell c = cells[i];
        const uint32_t n = cells[i+1].index - c.index;
        check(c.key < cells[i+1].key && n > 0 && n <= 10000 && cells[i+1].index > c.index);
        const double latitude = ((int(c.key / 72000) - 18000) + 0.5) / 200;
        check(abs(latitude) <= 73);
        const double scale = 0.111195 * cos(latitude * 0.017453292519943295);
        records.resize(n);
        check(bool(input.read(reinterpret_cast<char*>(records.data()), 12 * n)));
        boxes.clear(); veto.clear(); known.clear();
        for (unsigned j=0;j<n;++j) {
            const Segment &r = records[j];
            // Only symmetric base extracts. Refuse directional and malformed
            // input rather than lose a one-way restriction in conversion.
            check(r.forward == r.reverse && (!r.forward || (r.forward >= 300 && r.forward <= 25000)));
            check(abs(r.x - r.u) <= 5000 && abs(r.y - r.v) <= 5000);
            boxes.emplace_back(r, scale);
            if (!r.forward) { ++blank; veto.push_back(j); }
            else known.push_back(j);
        }
        for (size_t j=0; j<veto.size(); ++j) {
            const size_t a = veto[j];
            for (const size_t b : known) {
                if (!boxes[b].discard && records[a].forward != records[b].forward && boxes[a].overlaps(boxes[b])) {
                    boxes[b].discard = true;
                    veto.push_back(b);
                }
            }
        }
        const uint32_t offset = kept.size();
        for (const auto j : known) if (!boxes[j].discard) kept.push_back(records[j]);
        if (kept.size() > offset) directory.push_back({c.key, offset});
    }
    check(!kept.empty());
    h.count = directory.size();
    ofstream out(argv[2], ios::binary);
    out.write(reinterpret_cast<char*>(&h), 16);
    out.write(reinterpret_cast<char*>(directory.data()), 8 * directory.size());
    out.write(reinterpret_cast<char*>(kept.data()), 12 * kept.size());
    out.close();
    check(bool(out));
    cout << payload/12 << "," << blank << "," << payload/12-blank-kept.size() << "," << kept.size() << "\n";
    return 0;
} catch (const exception& e) { cerr << e.what() << "\n"; return 1; }
