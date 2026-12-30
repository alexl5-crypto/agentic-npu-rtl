"""Predict the archived RTL's first mismatch independently of simulation."""


def signed16(x):
    return ((x + 32768) % 65536) - 32768


# For e=0, r=0 and c=1 the software matrices in tb_p4_tracking2 have
# A[0,k] = -32768 and B[k,1] = signed16(4469 + 811*k).
column = [signed16(4469 + 811*k) for k in range(96)]
expected = -32768 * sum(column)
archived = -32768 * sum(column[1:] + column[-1:])
print("Expected", expected, "archived", archived, "difference", archived-expected)
assert (expected, archived) == (-4243062784, -4620189696)
